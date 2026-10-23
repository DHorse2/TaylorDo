# Database Docs

## Web-resource model

The research and prospecting model keeps people and web resources independent:

- web_resources identifies a forum or website by canonical URL and SHA-256.
- web_resource_discoveries records where and at what rank a resource was found.
- web_resource_pages records each fetch and its untrusted local archive file.
- web_resource_extracted_links optionally records normalized links found in a
  page. Link persistence is opt-in so research imports do not create large review
  queues by default.
- web_resource_contact_points holds extracted email, phone, and social values as
  unreviewed evidence.
- web_resource_tags provides reusable research categories.
- contact_web_resources links any contact to any resource without changing the
  contact record.

Downloaded HTML is evidence, not trusted application content. Do not execute
scripts, load active content, or treat a successful response as an endorsement.
