#Requires -Version 7.0
# File: Save-WebResearchPage.ps1
<#
.SYNOPSIS
Downloads one research page and stores a portable archive plus MySQL import.

.DESCRIPTION
Creates page content, page.json, and page.sql in a new output directory. The SQL
upserts the resource and inserts one immutable fetch record. Page content is
untrusted data and is never executed.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [uri] $Url,

    [string] $Name,

    [string] $Description,

    [ValidateSet('forum', 'website')]
    [string] $ResourceType = 'website',

    [Parameter(Mandatory)]
    [string] $OutputDirectory,

    [Parameter(Mandatory)]
    [string] $RepositoryRoot,

    [uri] $DiscoveredFromUrl,

    [string] $DiscoveryTitle,

    [ValidateRange(1, 65535)]
    [int] $DiscoveryRank,

    [string] $DiscoveryExternalId,

    [string[]] $Tags = @('prospecting', 'research'),

    [ValidateRange(1, 300)]
    [int] $TimeoutSeconds = 45,

    [ValidateRange(1, 100)]
    [int] $MaximumPageMegabytes = 15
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

function ConvertTo-SqlNumber {
    param([AllowNull()] $Value)

    if ($null -eq $Value) {
        return 'NULL'
    }
    return [Convert]::ToString(
        $Value,
        [Globalization.CultureInfo]::InvariantCulture
    )
}

function Get-CanonicalUrl {
    param([Parameter(Mandatory)][uri] $InputUrl)

    $builder = [UriBuilder]::new($InputUrl)
    $builder.Fragment = ''
    $builder.Host = $builder.Host.ToLowerInvariant()
    if (($builder.Scheme -eq 'https' -and $builder.Port -eq 443) -or
        ($builder.Scheme -eq 'http' -and $builder.Port -eq 80)) {
        $builder.Port = -1
    }
    return $builder.Uri.AbsoluteUri
}

function Read-LimitedResponseBytes {
    param(
        [Parameter(Mandatory)] $Response,
        [Parameter(Mandatory)][long] $MaximumBytes
    )

    $contentLength = $Response.Content.Headers.ContentLength
    if ($null -ne $contentLength -and $contentLength -gt $MaximumBytes) {
        throw "Response exceeds the $MaximumBytes-byte capture limit."
    }

    $inputStream = $Response.Content.ReadAsStream()
    $outputStream = [IO.MemoryStream]::new()
    try {
        $buffer = [byte[]]::new(65536)
        while (($read = $inputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            if (($outputStream.Length + $read) -gt $MaximumBytes) {
                throw "Response exceeds the $MaximumBytes-byte capture limit."
            }
            $outputStream.Write($buffer, 0, $read)
        }
        return $outputStream.ToArray()
    }
    finally {
        $inputStream.Dispose()
        $outputStream.Dispose()
    }
}

function Get-PageExtension {
    param([AllowNull()][string] $ContentType)

    if (-not $ContentType) {
        return '.bin'
    }
    if ($ContentType -match 'html') {
        return '.html'
    }
    if ($ContentType -match 'json') {
        return '.json'
    }
    if ($ContentType -match 'xml|rss|atom') {
        return '.xml'
    }
    if ($ContentType -match '^text/') {
        return '.txt'
    }
    return '.bin'
}

function Get-PageTitle {
    param(
        [Parameter(Mandatory)][byte[]] $Bytes,
        [AllowNull()][string] $Charset
    )

    $encoding = [Text.Encoding]::UTF8
    if ($Charset) {
        try {
            $encoding = [Text.Encoding]::GetEncoding($Charset.Trim('"'))
        }
        catch {
            $encoding = [Text.Encoding]::UTF8
        }
    }
    $text = $encoding.GetString($Bytes)
    $match = [regex]::Match($text, '(?is)<title[^>]*>(?<title>.*?)</title>')
    if (-not $match.Success) {
        return $null
    }
    $withoutTags = $match.Groups['title'].Value -replace '(?s)<[^>]+>', ' '
    return (
        [Net.WebUtility]::HtmlDecode($withoutTags) -replace '\s+', ' '
    ).Trim()
}

$resolvedRepositoryRoot = (Resolve-Path -LiteralPath $RepositoryRoot).Path
$resolvedOutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
$relativeOutputDirectory = [IO.Path]::GetRelativePath(
    $resolvedRepositoryRoot,
    $resolvedOutputDirectory
)
if ($relativeOutputDirectory -eq '..' -or
    $relativeOutputDirectory.StartsWith("..$([IO.Path]::DirectorySeparatorChar)")) {
    throw 'OutputDirectory must be inside RepositoryRoot.'
}

if (Test-Path -LiteralPath $resolvedOutputDirectory) {
    $existing = Get-ChildItem -LiteralPath $resolvedOutputDirectory -Force |
        Select-Object -First 1
    if ($existing) {
        throw "OutputDirectory is not empty: $resolvedOutputDirectory"
    }
}
else {
    New-Item -ItemType Directory -Path $resolvedOutputDirectory | Out-Null
}

$canonicalUrl = Get-CanonicalUrl $Url
$canonicalUrlHash = Get-StringSha256Hex $canonicalUrl
$capturedAt = [DateTimeOffset]::UtcNow
$captureKey = Get-StringSha256Hex (
    "$canonicalUrl|$($capturedAt.ToString('o'))"
)
$maximumBytes = $MaximumPageMegabytes * 1MB

$handler = [Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $true
$handler.AutomaticDecompression =
    [Net.DecompressionMethods]::GZip -bor
    [Net.DecompressionMethods]::Deflate -bor
    [Net.DecompressionMethods]::Brotli
$client = [Net.Http.HttpClient]::new($handler)
$client.Timeout = [TimeSpan]::FromSeconds($TimeoutSeconds)
$client.DefaultRequestHeaders.UserAgent.ParseAdd(
    'Mozilla/5.0 (compatible; TaylorDoResearch/1.0; archival research)'
)

$pageBytes = $null
$archivePath = $null
$archivePathHash = $null
$finalUrl = $null
$httpStatus = $null
$contentType = $null
$contentHash = $null
$contentLength = $null
$downloadedAt = $null
$fetchStatus = 'failed'
$fetchError = $null

try {
    try {
        $response = $client.GetAsync(
            $canonicalUrl,
            [Net.Http.HttpCompletionOption]::ResponseHeadersRead
        ).GetAwaiter().GetResult()
        try {
            $pageBytes = Read-LimitedResponseBytes $response $maximumBytes
            $finalUrl = $response.RequestMessage.RequestUri.AbsoluteUri
            $httpStatus = [int] $response.StatusCode
            $contentType = if ($response.Content.Headers.ContentType) {
                $response.Content.Headers.ContentType.ToString()
            }
            else {
                $null
            }
            $extension = Get-PageExtension $contentType
            $pageFileName = "page$extension"
            $pagePath = Join-Path $resolvedOutputDirectory $pageFileName
            [IO.File]::WriteAllBytes($pagePath, $pageBytes)
            $archivePath = [IO.Path]::GetRelativePath(
                $resolvedRepositoryRoot,
                $pagePath
            ).Replace('\', '/')
            $archivePathHash = Get-StringSha256Hex $archivePath
            $contentHash = Get-Sha256Hex $pageBytes
            $contentLength = $pageBytes.LongLength
            $downloadedAt = [DateTimeOffset]::UtcNow
            $fetchStatus = 'downloaded'
            if (-not $response.IsSuccessStatusCode) {
                $fetchError = "HTTP $httpStatus $($response.ReasonPhrase)"
            }

            if (-not $Name -and $contentType -match 'html') {
                $Name = Get-PageTitle (
                    $pageBytes
                ) $response.Content.Headers.ContentType.CharSet
            }
        }
        finally {
            $response.Dispose()
        }
    }
    catch {
        $fetchError = $_.Exception.Message
    }

    if (-not $Name) {
        $Name = ([uri] $canonicalUrl).DnsSafeHost
    }

    $manifest = [ordered]@{
        schemaVersion = '1.0'
        command = 'Save-WebResearchPage'
        resource = [ordered]@{
            resourceType = $ResourceType
            name = $Name
            canonicalUrl = $canonicalUrl
            canonicalUrlSha256 = $canonicalUrlHash
            domainName = ([uri] $canonicalUrl).DnsSafeHost.ToLowerInvariant()
            description = $Description
            prospectingStatus = 'unreviewed'
            tags = @($Tags | Sort-Object -Unique)
        }
        discovery = if ($DiscoveredFromUrl) {
            [ordered]@{
                sourceUrl = Get-CanonicalUrl $DiscoveredFromUrl
                sourceTitle = $DiscoveryTitle
                sourceRank = if ($DiscoveryRank) { $DiscoveryRank } else { $null }
                sourceExternalId = $DiscoveryExternalId
            }
        }
        else {
            $null
        }
        page = [ordered]@{
            requestedUrl = $canonicalUrl
            requestedUrlSha256 = $canonicalUrlHash
            finalUrl = $finalUrl
            captureKeySha256 = $captureKey
            archivePath = $archivePath
            archivePathSha256 = $archivePathHash
            fetchStatus = $fetchStatus
            httpStatus = $httpStatus
            contentType = $contentType
            contentBytes = $contentLength
            contentSha256 = $contentHash
            capturedAt = $capturedAt.ToString('o')
            downloadedAt = if ($downloadedAt) {
                $downloadedAt.ToString('o')
            }
            else {
                $null
            }
            fetchError = $fetchError
        }
    }

    $manifestPath = Join-Path $resolvedOutputDirectory 'page.json'
    $manifest | ConvertTo-Json -Depth 7 |
        Set-Content -LiteralPath $manifestPath -Encoding utf8NoBOM

    $sql = [Collections.Generic.List[string]]::new()
    $sql.Add('-- Generated by Save-WebResearchPage.ps1.')
    $sql.Add('-- Archived content is untrusted and must never be executed.')
    $sql.Add('START TRANSACTION;')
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
    $(ConvertTo-SqlString $ResourceType),
    $(ConvertTo-SqlString $Name),
    $(ConvertTo-SqlString $canonicalUrl),
    $(ConvertTo-SqlString $canonicalUrlHash),
    $(ConvertTo-SqlString $manifest.resource.domainName),
    $(ConvertTo-SqlString $Description),
    'unreviewed'
)
ON DUPLICATE KEY UPDATE
    id = LAST_INSERT_ID(id),
    name = VALUES(name),
    domain_name = VALUES(domain_name),
    description = COALESCE(VALUES(description), description),
    updated_at = CURRENT_TIMESTAMP(6);
SET @web_resource_id = LAST_INSERT_ID();
"@)

    if ($manifest.discovery) {
        $discoveryUrlHash = Get-StringSha256Hex $manifest.discovery.sourceUrl
        $sql.Add(@"
INSERT INTO web_resource_discoveries (
    web_resource_id,
    source_url,
    source_url_sha256,
    source_title,
    source_rank,
    source_external_id,
    discovered_at
) VALUES (
    @web_resource_id,
    $(ConvertTo-SqlString $manifest.discovery.sourceUrl),
    $(ConvertTo-SqlString $discoveryUrlHash),
    $(ConvertTo-SqlString $manifest.discovery.sourceTitle),
    $(ConvertTo-SqlNumber $manifest.discovery.sourceRank),
    $(ConvertTo-SqlString $manifest.discovery.sourceExternalId),
    $(ConvertTo-SqlString $capturedAt.UtcDateTime.ToString('yyyy-MM-dd HH:mm:ss.ffffff'))
)
ON DUPLICATE KEY UPDATE
    source_title = VALUES(source_title),
    source_rank = VALUES(source_rank),
    source_external_id = VALUES(source_external_id),
    discovered_at = VALUES(discovered_at);
"@)
    }

    foreach ($tag in $manifest.resource.tags) {
        $sql.Add(@"
INSERT INTO web_resource_tags (web_resource_id, tag_name)
VALUES (@web_resource_id, $(ConvertTo-SqlString $tag))
ON DUPLICATE KEY UPDATE tag_name = VALUES(tag_name);
"@)
    }

    $downloadedAtSql = if ($downloadedAt) {
        $downloadedAt.UtcDateTime.ToString('yyyy-MM-dd HH:mm:ss.ffffff')
    }
    else {
        $null
    }
    $sql.Add(@"
INSERT INTO web_resource_pages (
    web_resource_id,
    page_url,
    page_url_sha256,
    final_url,
    capture_key_sha256,
    archive_path,
    archive_path_sha256,
    fetch_status,
    http_status,
    content_type,
    content_bytes,
    content_sha256,
    downloaded_at,
    fetch_error
) VALUES (
    @web_resource_id,
    $(ConvertTo-SqlString $canonicalUrl),
    $(ConvertTo-SqlString $canonicalUrlHash),
    $(ConvertTo-SqlString $finalUrl),
    $(ConvertTo-SqlString $captureKey),
    $(ConvertTo-SqlString $archivePath),
    $(ConvertTo-SqlString $archivePathHash),
    $(ConvertTo-SqlString $fetchStatus),
    $(ConvertTo-SqlNumber $httpStatus),
    $(ConvertTo-SqlString $contentType),
    $(ConvertTo-SqlNumber $contentLength),
    $(ConvertTo-SqlString $contentHash),
    $(ConvertTo-SqlString $downloadedAtSql),
    $(ConvertTo-SqlString $fetchError)
)
ON DUPLICATE KEY UPDATE
    final_url = VALUES(final_url),
    archive_path = VALUES(archive_path),
    archive_path_sha256 = VALUES(archive_path_sha256),
    fetch_status = VALUES(fetch_status),
    http_status = VALUES(http_status),
    content_type = VALUES(content_type),
    content_bytes = VALUES(content_bytes),
    content_sha256 = VALUES(content_sha256),
    downloaded_at = VALUES(downloaded_at),
    fetch_error = VALUES(fetch_error);
"@)
    $sql.Add('COMMIT;')

    $sqlPath = Join-Path $resolvedOutputDirectory 'page.sql'
    $sql -join [Environment]::NewLine |
        Set-Content -LiteralPath $sqlPath -Encoding utf8NoBOM

    [pscustomobject]@{
        name = $Name
        requestedUrl = $canonicalUrl
        fetchStatus = $fetchStatus
        httpStatus = $httpStatus
        contentBytes = $contentLength
        outputDirectory = $resolvedOutputDirectory
        manifestPath = $manifestPath
        sqlPath = $sqlPath
        fetchError = $fetchError
    }
}
finally {
    $client.Dispose()
    $handler.Dispose()
}
