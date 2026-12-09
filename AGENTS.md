# rork-device

This repository is public. Anyone can read its code, docs, commit messages, pull requests and review comments, so write every one of them for a reader outside the company that maintains it.

## Keep private products out

Don't name or describe the company's private products, internal services or customers, or the people who reported a problem. That applies to pull request titles and descriptions, commit messages, review replies, issues, docs and code comments. Internal tickets, chat threads, dashboards and analytics stay out too.

Explain a change through rorkdevice itself and the systems it talks to, such as the command that failed, the error it returned, the iOS, macOS or Windows version, and the Apple service involved. When a bug shows up in an app built on rorkdevice, describe the conditions that trigger it in rorkdevice, not the app or who hit it. Write "On some Windows 11 PCs, `SavePairRecord` fails with 183" rather than naming the app that failed to install.

## Work clean room

Write new protocol code in rorkdevice from scratch, so that no more of it carries another project's license. The cryptexd client was adapted from go-ios before this rule and stays credited in `THIRD_PARTY_NOTICES.md`. Don't read how other projects implement these protocols in other languages, such as libimobiledevice in C, pymobiledevice3 in Python or go-ios in Go. Don't open their source, and don't port or translate it.

Do the research yourself. Find out how a device or an Apple service behaves by running rorkdevice against it and reading what comes back, such as the replies, the logs and captured traffic, and from Apple's own documentation. Bug reports and forum posts that describe what a service did are fine to read, as long as they don't quote another project's code.

## Write plain prose

Pull request descriptions, review replies, commit messages, the README and doc comments are read by people who have none of your context. Write them as plain, short, complete sentences that a careful engineer would write, in the order the reader needs them.

- Open with the outcome. Say what was broken and how someone would notice, then what changes.
- Use words the reader already knows. Don't coin terms, and define one the first time if you can't avoid it.
- Don't write "label: explanation" fragments, clauses chained with semicolons, or dash-separated phrases in place of sentences. Use a list, a table or a heading only when the content has that shape, and don't add bold or headings to a short text beyond the four a pull request description needs.
- Leave out what the reader wouldn't miss, such as the steps you tried along the way.
- DocC fields such as `- Parameters:`, `- Returns:` and `- Throws:` are markup and stay. A doc comment on public API tells callers what they can rely on, such as what it returns, what it leaves out and when it throws. Other comments explain why the code exists or why an obvious alternative was rejected, not what the code does.

A pull request description always has four parts under the headings Problem, Change, Testing and Known issues, however short it is. Problem says what was broken and how it showed up. Change says what the pull request does about it. Testing says how the change was verified and what that showed. Known issues says what is still unverified or left for later. Keep each part to what a reviewer needs in order to decide.
