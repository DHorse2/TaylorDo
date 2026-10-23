# Feedspot Hard Drive Forums Import

Source: https://forums.feedspot.com/hard_drive_forums/

Captured on 2026-08-16 with the two EntityDatabase commands:

1. Save-WebResearchPage.ps1 archived the source page and each discovered forum
   page, then generated resource and page SQL.
2. Get-WebResearchPageData.ps1 identified the forum resources and extracted
   unreviewed email, phone, and social contact candidates. General page links
   were intentionally omitted from the generated SQL.

The accessible Feedspot HTML contained 12 ranked forum entries even though its
page title said Top 15. All 12 visible entries are represented here.

Eight forum requests returned 2xx responses. Four returned HTTP 403 responses;
their response bodies and exact statuses are preserved. The Tech Support Forum
returned HTTP 202 and is included among the 2xx captures.

Run import.sql from this directory with the MySQL client after selecting the
target database. No MySQL client or configured live EntityDatabase instance was
available during capture, so the generated SQL was validated statically but not
applied to a live server.

Archived page content is untrusted research evidence. Do not execute scripts or
load active content from the saved files.
