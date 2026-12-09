# QC-04 Community review

QC-04 covers the public Community feed and controlled first contact. The existing Community and messaging services remain the source of truth.

| V4 requirement | Implementation evidence |
|---|---|
| SOC-01 and SOC-07 | Typed publishing, existing author and organization authorization, expiry, chronological keyset paging and explicit matching reasons. |
| SOC-02 | Session-local saved posts, followed sectors and hidden posts. Author reporting and withdrawal use the existing server actions. Durable account saves remain QC-06. |
| SOC-03 and DATA-09 | Existing consent and block checks apply to first contact. A commercial request initiated by an importer binds to the eligible supplier organization before a chat is created. |
| SOC-04 and moderation | Existing case-scoped review, evidence, retention and independent appeals remain behind authorized server routes. The public app offers reporting and appeals. |
| SOC-05 and SOC-08 | Published product, country and sector matching keeps both importer roles out of product results. Contact notices are generic, deduplicated, and in-app only. Existing opportunity preferences and delivery gates remain in effect. |

Company-follow identities, threaded public replies and attachments, and verified experience reviews are outside this feed increment and have no new public controls. The prior V4 gaps in those capabilities remain open. Live verification is pending under [QC-09](QC09_DEFERRED_ACCEPTANCE.md).
