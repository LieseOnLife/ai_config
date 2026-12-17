# Oncall Slack scope

Use this discovery process for the Oncall watcher, the Primary Oncall sync and the Cloud Admin sync. Each weekly skill applies its own inclusion policy; Cloud Admin includes untagged and resolved support asks. Search from the requested window's first day through now. Slack's `after:YYYY-MM-DD` is date-only and exclusive: search from the previous day, then filter message timestamps strictly after the actual cutoff. Page every result, sorted by timestamp, with bots included. Collect distinct roots from the permalink's `thread_ts`, or `Message_ts` when there is no parent; a root may be weeks older than the window. Ignore deleted messages and `set the channel topic` posts.

## cloud-accounts-support (`C08MPTABY23`)

For the Oncall watcher and Primary sync, keep a thread when Saje (`U01D2L9K04T`) was mentioned or replied, `@cloud-accounts-oncall` (`S08BU18JQ0J`) or the ITAR group (`S09FU66CT6C`) was mentioned, or it is a `:govcloud:` request. Tag ITAR group and gov requests `#oncall/itar`. The group ping may be in an older parent or reply; Slack keyword search does not match user-group mentions. Page **all channel messages** in the window, find changed roots, and read each selected unowned root's full thread to check its history. Include bot messages: Cloud Accounts Support Forwarder crossposts carry group mentions. A live worker owns its thread, so route its new messages directly instead of re-reading the thread.

## cloud-quota (`C0A0P6WBZBP`)

For the Oncall watcher and Primary sync, keep every request thread with activity in the window, even without a mention. For an off-topic ask, include it only if Saje replied; otherwise report it under needs attention. Name a linked CAPA key in the description. The watcher surfaces candidates; the orchestrator or worker applies this semantic off-topic check.

The watcher independently verifies every search candidate against the claimed channel and root via the thread API; an unquoted `Message TS:` metadata line must match the candidate timestamp. It caps thread page reads at 100 per cycle and keeps the Slack cursor in place when the cap is reached. For an unowned selected thread, read the full discussion before classifying it; for an owned thread, let the worker interpret it. Link the parent, not an individual reply: `https://dd.enterprise.slack.com/archives/<channel>/p<parent-ts-without-dot>`. A standalone forward or bump may refer to an older parent; follow that relationship before adding a duplicate.
