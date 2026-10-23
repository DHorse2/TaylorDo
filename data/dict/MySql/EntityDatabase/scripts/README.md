# Scripts

Place repeatable database operation scripts here.

Use PowerShell 7 for project scripts.

- Save-WebResearchPage.ps1 downloads and archives one page and writes its
  resource/page database import records.
- Get-WebResearchPageData.ps1 extracts links and candidate contact points from an
  archived page and writes additive, unreviewed database import records. General
  links are omitted unless IncludeLinks is supplied; forum-list resources and
  contact points are retained by default.

## Usage

Download and store one page:

    pwsh -File ./Save-WebResearchPage.ps1 -Url https://example.com/ -Name Example -ResourceType website -OutputDirectory ./imports/example -RepositoryRoot D:/path/to/repository

Scrape the stored page for contacts:

    pwsh -File ./Get-WebResearchPageData.ps1 -PageManifestPath ./imports/example/page.json -RepositoryRoot D:/path/to/repository

Use Profile FeedspotForumList to identify ranked forum resources in a Feedspot
page. Add IncludeLinks only when a full link inventory is explicitly wanted,
such as a separate MCP-assisted analysis.

- `bootstrap-dev.ps1` creates the local database container and applies the primary contacts table definition.
