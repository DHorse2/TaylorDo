#Requires -Version 7.0
# File: Get-WebResearchPageData.ps1
<#
.SYNOPSIS
Extracts links and unreviewed contact points from an archived research page.

.DESCRIPTION
Reads page.json from Save-WebResearchPage, parses the archived HTML without
executing it, and writes page-data.json plus page-data.sql. The FeedspotForumList
profile additionally identifies the ranked forum resources on a Feedspot list.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $PageManifestPath,

    [Parameter(Mandatory)]
    [string] $RepositoryRoot,

    [string] $OutputDirectory,

    [ValidateSet('Generic', 'FeedspotForumList')]
    [string] $Profile = 'Generic',

    [switch] $IncludeLinks
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Sha256Hex {
    param([Parameter(Mandatory)][byte[]] $Bytes)

    return [Convert]::ToHexString(
        [Security.Cryptography.SHA256]::HashData($Bytes)
    ).ToLowerInvariant()
}

function Get-StringSha256Hex {
    param([Parameter(Mandatory)][string] $Value)

    return Get-Sha256Hex -Bytes ([Text.Encoding]::UTF8.GetBytes($Value))
}

function ConvertTo-SqlString {
    param([AllowNull()][string] $Value)

    if ($null -eq $Value) {
        return 'NULL'
    }
    return "'$(($Value -replace "'", "''"))'"
}

function ConvertFrom-HtmlFragment {
    param([Parameter(Mandatory)][AllowEmptyString()][string] $Value)

    if (-not $Value) {
        return ''
    }
    $withoutTags = $Value -replace '(?s)<[^>]+>', ' '
    return (
        [Net.WebUtility]::HtmlDecode($withoutTags) -replace '\s+', ' '
    ).Trim()
}

function Get-HtmlAttribute {
    param(
        [Parameter(Mandatory)][string] $Attributes,
        [Parameter(Mandatory)][string] $Name
    )

    $escapedName = [regex]::Escape($Name)
    $match = [regex]::Match(
        $Attributes,
        "(?is)\b$escapedName\s*=\s*(?:""(?<double>[^""]*)""|'(?<single>[^']*)'|(?<bare>[^\s>]+))"
    )
    if (-not $match.Success) {
        return $null
    }
    foreach ($groupName in @('double', 'single', 'bare')) {
        if ($match.Groups[$groupName].Success) {
            return [Net.WebUtility]::HtmlDecode(
                $match.Groups[$groupName].Value
            )
        }
    }
    return $null
}

function Resolve-ResearchUrl {
    param(
        [Parameter(Mandatory)][string] $Value,
        [Parameter(Mandatory)][uri] $BaseUrl
    )

    $candidate = [Net.WebUtility]::HtmlDecode($Value).Trim()
    if (-not $candidate -or $candidate.StartsWith('#') -or
        $candidate -match '^(?i:javascript|data):') {
        return $null
    }
    if ($candidate -match '^(?i:mailto|tel):') {
        return $candidate
    }

    $resolved = $null
    if (-not [uri]::TryCreate($BaseUrl, $candidate, [ref] $resolved)) {
        return $null
    }
    if ($resolved.Scheme -notin @('http', 'https')) {
        return $null
    }

    $builder = [UriBuilder]::new($resolved)
    $builder.Fragment = ''
    $builder.Host = $builder.Host.ToLowerInvariant()
    if (($builder.Scheme -eq 'https' -and $builder.Port -eq 443) -or
        ($builder.Scheme -eq 'http' -and $builder.Port -eq 80)) {
        $builder.Port = -1
    }
    return $builder.Uri.AbsoluteUri
}

function Get-LinkKind {
    param([Parameter(Mandatory)][string] $Url)

    if ($Url -match '^(?i:mailto):') {
        return 'email'
    }
    if ($Url -match '^(?i:tel):') {
        return 'phone'
    }
    if ($Url -match '^https?://') {
        $targetHost = ([uri] $Url).DnsSafeHost.ToLowerInvariant()
        $socialHosts = @(
            'facebook.com',
            'instagram.com',
            'linkedin.com',
            'mastodon.social',
            'threads.net',
            'tiktok.com',
            'twitter.com',
            'x.com',
            'youtube.com'
        )
        foreach ($socialHost in $socialHosts) {
            if ($targetHost -eq $socialHost -or
                $targetHost.EndsWith(".$socialHost")) {
                return 'social'
            }
        }
    }
    if ($Url -match '(?i)(/feed/?$|\.rss(?:\?|$)|\.xml(?:\?|$)|/rss(?:/|\?|$)|atom)') {
        return 'feed'
    }
    return 'page'
}

function Get-NormalizedEmail {
    param([Parameter(Mandatory)][string] $Value)

    return $Value.Trim().ToLowerInvariant()
}

function Get-NormalizedPhone {
    param([Parameter(Mandatory)][string] $Value)

    $trimmed = ($Value -replace '\s+', ' ').Trim()
    if (-not $trimmed.StartsWith('+') -and $trimmed -notmatch '[\s().-]') {
        return $null
    }
    $digits = $trimmed -replace '\D', ''
    if ($digits.Length -lt 7 -or $digits.Length -gt 15) {
        return $null
    }
    return $trimmed
}

$resolvedRepositoryRoot = (Resolve-Path -LiteralPath $RepositoryRoot).Path
$resolvedManifestPath = (Resolve-Path -LiteralPath $PageManifestPath).Path
$manifest = Get-Content -Raw -LiteralPath $resolvedManifestPath |
    ConvertFrom-Json -Depth 10

if ($manifest.command -ne 'Save-WebResearchPage') {
    throw 'PageManifestPath was not produced by Save-WebResearchPage.'
}
if ($manifest.page.fetchStatus -ne 'downloaded' -or
    -not $manifest.page.archivePath) {
    throw 'The page manifest does not reference a downloaded archive.'
}

$pagePath = Join-Path $resolvedRepositoryRoot (
    $manifest.page.archivePath.Replace('/', [IO.Path]::DirectorySeparatorChar)
)
$resolvedPagePath = (Resolve-Path -LiteralPath $pagePath).Path
$relativePagePath = [IO.Path]::GetRelativePath(
    $resolvedRepositoryRoot,
    $resolvedPagePath
)
if ($relativePagePath -eq '..' -or
    $relativePagePath.StartsWith("..$([IO.Path]::DirectorySeparatorChar)")) {
    throw 'The archived page resolves outside RepositoryRoot.'
}

if (-not $OutputDirectory) {
    $OutputDirectory = Split-Path -Parent $resolvedManifestPath
}
$resolvedOutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Force -Path $resolvedOutputDirectory | Out-Null

$pageBytes = [IO.File]::ReadAllBytes($resolvedPagePath)
if ((Get-Sha256Hex $pageBytes) -ne $manifest.page.contentSha256) {
    throw 'Archived page SHA-256 does not match page.json.'
}

$pageText = [Text.Encoding]::UTF8.GetString($pageBytes)
$baseUrlValue = if ($manifest.page.finalUrl) {
    $manifest.page.finalUrl
}
else {
    $manifest.page.requestedUrl
}
$baseUrl = [uri] $baseUrlValue
$baseMatch = [regex]::Match(
    $pageText,
    '(?is)<base\b(?<attributes>[^>]*)>'
)
if ($baseMatch.Success) {
    $baseHref = Get-HtmlAttribute $baseMatch.Groups['attributes'].Value 'href'
    if ($baseHref) {
        $resolvedBase = Resolve-ResearchUrl $baseHref $baseUrl
        if ($resolvedBase -and $resolvedBase -match '^https?://') {
            $baseUrl = [uri] $resolvedBase
        }
    }
}

$linksByHash = [ordered]@{}
$contactPointsByKey = [ordered]@{}

function Add-ContactPoint {
    param(
        [Parameter(Mandatory)][string] $Type,
        [Parameter(Mandatory)][AllowEmptyString()][string] $Value,
        [AllowNull()][string] $Context
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return
    }
    $normalizedValue = switch ($Type) {
        'email' { Get-NormalizedEmail $Value }
        'phone' { Get-NormalizedPhone $Value }
        default { $Value.Trim() }
    }
    if (-not $normalizedValue) {
        return
    }
    $hash = Get-StringSha256Hex $normalizedValue
    $key = "$Type|$hash"
    if (-not $contactPointsByKey.Contains($key)) {
        $contactPointsByKey[$key] = [ordered]@{
            contactType = $Type
            contactValue = $normalizedValue
            contactValueSha256 = $hash
            sourceContext = $Context
            reviewStatus = 'unreviewed'
        }
    }
}

function Add-ExtractedLink {
    param(
        [Parameter(Mandatory)][string] $TargetUrl,
        [AllowNull()][string] $LinkText,
        [AllowNull()][string] $RelValue,
        [AllowNull()][string] $SourceElement,
        [AllowNull()][string] $SourceClass,
        [AllowNull()][string] $SourceContext
    )

    if ([string]::IsNullOrWhiteSpace($TargetUrl)) {
        return
    }
    $resolvedTarget = Resolve-ResearchUrl $TargetUrl $baseUrl
    if (-not $resolvedTarget) {
        return
    }
    $hash = Get-StringSha256Hex $resolvedTarget
    if (-not $linksByHash.Contains($hash)) {
        $sameDomain = $false
        if ($resolvedTarget -match '^https?://') {
            $sameDomain = ([uri] $resolvedTarget).DnsSafeHost -eq
                $baseUrl.DnsSafeHost
        }
        $kind = Get-LinkKind $resolvedTarget
        $linksByHash[$hash] = [ordered]@{
            targetUrl = $resolvedTarget
            targetUrlSha256 = $hash
            linkText = $LinkText
            linkKind = $kind
            isSameDomain = $sameDomain
            relValue = $RelValue
            sourceElement = $SourceElement
            sourceClass = $SourceClass
            sourceContext = $SourceContext
        }

        if ($kind -eq 'email') {
            $email = $resolvedTarget.Substring(7).Split('?')[0]
            Add-ContactPoint 'email' $email $SourceContext
        }
        elseif ($kind -eq 'phone') {
            $phone = $resolvedTarget.Substring(4).Split('?')[0]
            Add-ContactPoint 'phone' $phone $SourceContext
        }
        elseif ($kind -eq 'social') {
            Add-ContactPoint 'social' $resolvedTarget $SourceContext
        }
    }
}

$anchorPattern = [regex]::new(
    '(?is)<a\b(?<attributes>[^>]*)>(?<body>.*?)</a>'
)
foreach ($anchorMatch in $anchorPattern.Matches($pageText)) {
    $attributes = $anchorMatch.Groups['attributes'].Value
    $href = Get-HtmlAttribute $attributes 'href'
    if (-not $href) {
        continue
    }
    $linkText = ConvertFrom-HtmlFragment $anchorMatch.Groups['body'].Value
    $relValue = Get-HtmlAttribute $attributes 'rel'
    $classValue = Get-HtmlAttribute $attributes 'class'
    Add-ExtractedLink $href $linkText $relValue 'a' $classValue $linkText
}

$visibleText = $pageText
$visibleText = $visibleText -replace '(?is)<!--.*?-->', ' '
$visibleText = $visibleText -replace '(?is)<script\b.*?</script>', ' '
$visibleText = $visibleText -replace '(?is)<style\b.*?</style>', ' '
$visibleText = ConvertFrom-HtmlFragment $visibleText

$bareUrlPattern = [regex]::new(
    "(?i)\bhttps?://[^\s<>'""]+"
)
foreach ($urlMatch in $bareUrlPattern.Matches($visibleText)) {
    $bareUrl = $urlMatch.Value.TrimEnd('.', ',', ';', ':', ')', ']', '}')
    Add-ExtractedLink $bareUrl $bareUrl $null 'text' $null $bareUrl
}

$emailPattern = [regex]::new(
    '(?i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,63}\b'
)
foreach ($emailMatch in $emailPattern.Matches($visibleText)) {
    Add-ContactPoint 'email' $emailMatch.Value $emailMatch.Value
}

$phonePattern = [regex]::new(
    '(?<![\w.])(?:\+\d[\d\s().-]{5,}\d|(?:\(\d{2,4}\)|\d{3})[\s.-]\d{3}[\s.-]\d{4})(?!\w)'
)
foreach ($phoneMatch in $phonePattern.Matches($visibleText)) {
    Add-ContactPoint 'phone' $phoneMatch.Value $phoneMatch.Value
}

$discoveredResources = @()
if ($Profile -eq 'FeedspotForumList') {
    $entryPattern = [regex]::new(
        '(?is)<h3[^>]*id="h(?<externalId>\d+)"[^>]*class="[^"]*feed_heading[^"]*"[^>]*>\s*(?<rank>\d+)\.\s*<span[^>]*>(?<title>.*?)</span>\s*</h3>\s*<p(?<attributes>[^>]*)>(?<body>.*?)</p>'
    )
    $forumAnchorPattern = [regex]::new(
        '(?is)<a[^>]*class="[^"]*\bext\b[^"]*"[^>]*href="(?<url>https?://[^"]+)"'
    )
    $forumTextPattern = [regex]::new(
        '(?is)<span[^>]*class="[^"]*\bext-new\b[^"]*"[^>]*>\s*(?<url>https?://[^<\s]+)'
    )
    $descriptionPattern = [regex]::new(
        '(?is)<span[^>]*class="[^"]*feed_desc[^"]*"[^>]*>(?<description>.*?)(?:<span[^>]*class="[^"]*feed_desc_mrbtnew|<a[^>]*class="[^"]*pub-edit-desc)'
    )

    foreach ($entryMatch in $entryPattern.Matches($pageText)) {
        $body = $entryMatch.Groups['body'].Value
        $forumUrlMatch = $forumAnchorPattern.Match($body)
        if (-not $forumUrlMatch.Success) {
            $forumUrlMatch = $forumTextPattern.Match($body)
        }
        if (-not $forumUrlMatch.Success) {
            continue
        }
        $forumUrl = Resolve-ResearchUrl (
            $forumUrlMatch.Groups['url'].Value
        ) $baseUrl
        $descriptionMatch = $descriptionPattern.Match($body)
        $discoveredResources += [ordered]@{
            rank = [int] $entryMatch.Groups['rank'].Value
            externalId = $entryMatch.Groups['externalId'].Value
            resourceType = 'forum'
            name = ConvertFrom-HtmlFragment $entryMatch.Groups['title'].Value
            url = $forumUrl
            description = if ($descriptionMatch.Success) {
                ConvertFrom-HtmlFragment (
                    $descriptionMatch.Groups['description'].Value
                )
            }
            else {
                $null
            }
        }
    }
}

$links = @()
if ($IncludeLinks) {
    $links = @($linksByHash.Values)
}
$contactPoints = @($contactPointsByKey.Values)
$result = [ordered]@{
    schemaVersion = '1.0'
    command = 'Get-WebResearchPageData'
    profile = $Profile
    pageCaptureKeySha256 = $manifest.page.captureKeySha256
    pageArchivePath = $manifest.page.archivePath
    extractedAt = [DateTimeOffset]::UtcNow.ToString('o')
    linkCount = $links.Count
    contactPointCount = $contactPoints.Count
    discoveredResourceCount = $discoveredResources.Count
    links = $links
    contactPoints = $contactPoints
    discoveredResources = $discoveredResources
}

$jsonPath = Join-Path $resolvedOutputDirectory 'page-data.json'
$result | ConvertTo-Json -Depth 7 |
    Set-Content -LiteralPath $jsonPath -Encoding utf8NoBOM

$sql = [Collections.Generic.List[string]]::new()
$sql.Add('-- Generated by Get-WebResearchPageData.ps1.')
$sql.Add('-- Contact points remain unreviewed and do not create contact records.')
$sql.Add('START TRANSACTION;')
$sql.Add(@"
SET @web_resource_page_id = (
    SELECT id
    FROM web_resource_pages
    WHERE capture_key_sha256 = $(ConvertTo-SqlString $manifest.page.captureKeySha256)
    LIMIT 1
);
"@)

foreach ($link in $links) {
    $isSameDomain = if ($link.isSameDomain) { 1 } else { 0 }
    $sql.Add(@"
INSERT INTO web_resource_extracted_links (
    web_resource_page_id,
    target_url,
    target_url_sha256,
    link_text,
    link_kind,
    is_same_domain,
    rel_value,
    source_element,
    source_class,
    source_context
)
SELECT
    @web_resource_page_id,
    $(ConvertTo-SqlString $link.targetUrl),
    $(ConvertTo-SqlString $link.targetUrlSha256),
    $(ConvertTo-SqlString $link.linkText),
    $(ConvertTo-SqlString $link.linkKind),
    $isSameDomain,
    $(ConvertTo-SqlString $link.relValue),
    $(ConvertTo-SqlString $link.sourceElement),
    $(ConvertTo-SqlString $link.sourceClass),
    $(ConvertTo-SqlString $link.sourceContext)
WHERE @web_resource_page_id IS NOT NULL
ON DUPLICATE KEY UPDATE
    link_text = VALUES(link_text),
    link_kind = VALUES(link_kind),
    is_same_domain = VALUES(is_same_domain),
    rel_value = VALUES(rel_value),
    source_element = VALUES(source_element),
    source_class = VALUES(source_class),
    source_context = VALUES(source_context);
"@)
}

foreach ($contactPoint in $contactPoints) {
    $sql.Add(@"
INSERT INTO web_resource_contact_points (
    web_resource_page_id,
    contact_type,
    contact_value,
    contact_value_sha256,
    source_context,
    review_status
)
SELECT
    @web_resource_page_id,
    $(ConvertTo-SqlString $contactPoint.contactType),
    $(ConvertTo-SqlString $contactPoint.contactValue),
    $(ConvertTo-SqlString $contactPoint.contactValueSha256),
    $(ConvertTo-SqlString $contactPoint.sourceContext),
    'unreviewed'
WHERE @web_resource_page_id IS NOT NULL
ON DUPLICATE KEY UPDATE
    source_context = VALUES(source_context);
"@)
}

if ($discoveredResources.Count -gt 0) {
    $sourceUrl = $manifest.resource.canonicalUrl
    $sourceUrlHash = Get-StringSha256Hex $sourceUrl
    $discoveredAtSql = (
        [DateTimeOffset] $result.extractedAt
    ).UtcDateTime.ToString('yyyy-MM-dd HH:mm:ss.ffffff')

    foreach ($discoveredResource in $discoveredResources) {
        $resourceUrlHash = Get-StringSha256Hex $discoveredResource.url
        $resourceDomain = ([uri] $discoveredResource.url).DnsSafeHost.ToLowerInvariant()
        $sql.Add(@"
INSERT INTO web_resources (
    resource_type,
    name,
    canonical_url,
    canonical_url_sha256,
    domain_name,
    description,
    prospecting_status
) VALUES (
    $(ConvertTo-SqlString $discoveredResource.resourceType),
    $(ConvertTo-SqlString $discoveredResource.name),
    $(ConvertTo-SqlString $discoveredResource.url),
    $(ConvertTo-SqlString $resourceUrlHash),
    $(ConvertTo-SqlString $resourceDomain),
    $(ConvertTo-SqlString $discoveredResource.description),
    'unreviewed'
)
ON DUPLICATE KEY UPDATE
    id = LAST_INSERT_ID(id),
    name = VALUES(name),
    domain_name = VALUES(domain_name),
    description = VALUES(description),
    updated_at = CURRENT_TIMESTAMP(6);
SET @discovered_web_resource_id = LAST_INSERT_ID();

INSERT INTO web_resource_discoveries (
    web_resource_id,
    source_url,
    source_url_sha256,
    source_title,
    source_rank,
    source_external_id,
    discovered_at
) VALUES (
    @discovered_web_resource_id,
    $(ConvertTo-SqlString $sourceUrl),
    $(ConvertTo-SqlString $sourceUrlHash),
    $(ConvertTo-SqlString $manifest.resource.name),
    $($discoveredResource.rank),
    $(ConvertTo-SqlString $discoveredResource.externalId),
    $(ConvertTo-SqlString $discoveredAtSql)
)
ON DUPLICATE KEY UPDATE
    source_title = VALUES(source_title),
    source_rank = VALUES(source_rank),
    source_external_id = VALUES(source_external_id),
    discovered_at = VALUES(discovered_at);
"@)

        foreach ($tag in @('forum', 'hard-drive', 'prospecting', 'research', 'storage')) {
            $sql.Add(@"
INSERT INTO web_resource_tags (web_resource_id, tag_name)
VALUES (@discovered_web_resource_id, $(ConvertTo-SqlString $tag))
ON DUPLICATE KEY UPDATE tag_name = VALUES(tag_name);
"@)
        }
    }
}

$sql.Add('COMMIT;')
$sqlPath = Join-Path $resolvedOutputDirectory 'page-data.sql'
$sql -join [Environment]::NewLine |
    Set-Content -LiteralPath $sqlPath -Encoding utf8NoBOM

[pscustomobject]@{
    profile = $Profile
    linkCount = $links.Count
    contactPointCount = $contactPoints.Count
    discoveredResourceCount = $discoveredResources.Count
    jsonPath = $jsonPath
    sqlPath = $sqlPath
}
