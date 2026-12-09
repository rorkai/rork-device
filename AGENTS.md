# rork-device

This repository is public. Anyone can read its code, docs, commit messages, pull requests and review comments, so write every one of them for a reader outside the company that maintains it.

## Keep private products out

Don't name or describe the company's private products, internal services or customers, or the people who reported a problem. That applies to pull request titles and descriptions, commit messages, review replies, issues, docs and code comments. Internal tickets, chat threads, dashboards and analytics stay out too.

Explain a change through rorkdevice itself and the systems it talks to, such as the command that failed, the error it returned, the iOS, macOS or Windows version, and the Apple service involved. When a bug shows up in an app built on rorkdevice, describe the conditions that trigger it in rorkdevice, not the app or who hit it. Write "On some Windows 11 PCs, `SavePairRecord` fails with 183" rather than naming the app that failed to install.

## Work clean room

rorkdevice is developed clean room. Learn how a device or an Apple service behaves by running rorkdevice against it and from published documentation. You can also run another tool against the same device as a black box and compare the replies, as long as you don't read its code. Don't open, read, port or translate another implementation of these protocols in any language, Swift included, and don't ask a code-search or code-wiki service to summarize one. [Docs/CleanRoom.md](Docs/CleanRoom.md) lists the sources you can use and explains how to show in a pull request where a behavior came from.

## Write plain prose

Pull request descriptions, review replies, commit messages, the README and doc comments are read by people who have none of your context. Write them as plain, short, complete sentences that a careful engineer would write, in the order the reader needs them.

- Open with the outcome. Say what was broken and how someone would notice, then what changes.
- Use words the reader already knows. Don't coin terms, and define one the first time if you can't avoid it.
- Don't write "label: explanation" fragments, clauses chained with semicolons, or dash-separated phrases in place of sentences. Use a list, a table or a heading only when the content has that shape, and don't add bold or headings to a short text beyond the four a pull request description needs.
- Leave out what the reader wouldn't miss, such as the steps you tried along the way.
- DocC fields such as `- Parameters:`, `- Returns:` and `- Throws:` are markup and stay. A doc comment on public API tells callers what they can rely on, such as what it returns, what it leaves out and when it throws. Other comments explain why the code exists or why an obvious alternative was rejected, not what the code does.

A pull request description always has four parts under the headings Problem, Change, Testing and Known issues, however short it is. Problem says what was broken and how it showed up. Change says what the pull request does about it. Testing says what was run and what it showed, in a sentence or two, without listing every command or test and without tables of runs. Known issues says what is still unverified or left for later.

Keep a pull request description short enough to read in a minute, about 200 words and never more than 300, however large the change. Give each part two or three sentences or up to three short bullets. Don't walk through the diff file by file, restate what the code already shows, or open points with bold lead-ins. Detail a reviewer might want belongs in the commit messages or the docs. Keep review replies to one or two sentences.
