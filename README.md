# LinkedIn Member Data

**IMPORTANT!** <p style="color: red;">This app only works for citizens of the EU and Switzerland. LinkedIn issues the required member token to those members, and the snapshot download depends on it.</p>

LinkedIn Member Data is a Mac app that downloads your LinkedIn member snapshot, lets you review it, and writes the sections you choose to Markdown, JSON, or YAML.

It talks only to the [Member Snapshot API](https://learn.microsoft.com/en-us/linkedin/dma/member-data-portability/member-data-portability-member/?view=li-dma-data-portability-2026-11). It does not download Pages data or the changelog. Nothing is written to disk until you export. The access token is not included in the export and is not written to the Logs tab.

For building and testing, see [DEVELOPMENT.md](DEVELOPMENT.md).

## What you need

- macOS 14 or later
- A LinkedIn member access token for an app that has the Member Data Portability API (Member) product and the `r_dma_portability_self_serve` scope

LinkedIn currently lets members in the European Economic Area and Switzerland consent to that token. Create it in LinkedIn’s OAuth Token Generator. Paste the token itself. A leading `Bearer` label and surrounding quotes are removed.

## Open the app

Double-click `build/LinkedIn Member Data.app` after it has been packaged, or run the debug build with:

```sh
swift run --build-system native MemberData
```

The first time the app has no saved token, it asks for one.

## Access token

[How to generate the member access token](https://learn.microsoft.com/en-us/linkedin/dma/member-data-portability/member-data-portability-member/?view=li-dma-data-portability-2026-11) is in LinkedIn’s Member Data Portability guide. Paste that token here.

Use **Token** in the toolbar, or **Data > Access Token…**.

- **Show token** reveals the field while you paste.
- **Save in Keychain** keeps the token on this Mac, available only while the Mac is unlocked. The next launch loads it and starts a fetch.
- **Done** saves the token and downloads every section.
- **Clear**, then **Done**, removes the token from the app. If one was saved, it is also removed from the Keychain.
- **Cancel** leaves the current token unchanged.

A rejected token stops the fetch and offers the token sheet again. Generate a new token if LinkedIn no longer accepts the old one.

## Fetch

**Fetch** (or **Data > Fetch**, Command-R) downloads every section. While that is running, the same control becomes **Stop** and cancels the download. Sections that already arrived stay on screen.

The app requests each section from `api.linkedin.com` with `Linkedin-Version: 202312`. That is the only version the snapshot endpoint accepts. A section with no rows is empty, not a failure. A section LinkedIn refuses, including some names still listed in the documentation, shows an error in that section and in Logs. Fetching does not depend on the checkboxes or the group dropdown: those only change what you see and what you export.

The status line shows progress, then a count of records, included sections, and failures.

## Review

The window has two tabs.

**Data** is one scrolling document. Each section has a title, a checkbox, and its records. The text is read-only and expands with the content. Click a title to collapse or expand that section. **Collapse all** and **Expand all** apply to the sections currently in the document.

The checkbox chooses whether the section is included in an export. Unchecking it grays the text. It does not delete the download.

Above the document:

- **Filter by section title** matches the title, the API name, or the short description.
- **Hide empty sections** hides sections that have no records.
- The group menu shows **All**, **Profile**, **Network**, **Activity**, **Career**, or **Account**. A group shows only its sections, with each checkbox left as you set it. **All** shows every section. Search and **Hide empty sections** still apply.

| Group | What it shows |
| --- | --- |
| Profile | Biography, positions, education, skills, and the other profile fields |
| Network | Connections, follows, invitations, groups, events, inbox, and premium notes |
| Activity | Posts, comments, reactions, articles, saves, searches, and rich media |
| Career | Job applications, saved jobs, Easy Apply, and LinkedIn Learning |
| Account | Registration and security, ads, receipts, and services |

Headings in the document stay in the finer groups (Profile, Network, Messages, Jobs, and so on). A heading disappears when every section under it is hidden.

**Logs** lists fetch activity for this session: start and finish, each section, page counts, warnings, and errors. It is cleared when you quit. It never contains the token.

## Export

Export is available once at least one checked section has text. Use the **Export** toolbar menu, or the Data menu:

- **Export Markdown…**
- **Export JSON…** (Command-E)
- **Export YAML…**

The save panel opens in Documents. The suggested name is `linkedin-member-data-YYYY-MM-DD` with the extension `md`, `json`, or `yaml`.

Only checked sections with text are written, in the order they appear in the document. Markdown keeps that text under each section title. JSON and YAML turn `Key: value` lines into fields. Records are separated by a line that contains only `---`. A section that is ordinary prose becomes one `Text` field. Empty values are left out of the on-screen text, so they are absent from the file as well.

Fetched data stays in memory until you quit. Quit and reopen, and the sections are empty until the next fetch. A token saved in the Keychain is still there.
