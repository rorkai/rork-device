# rork-device

This repository is public. Anyone can read its code, docs, commit messages, pull requests and review comments, so write every one of them for a reader outside the company that maintains it.

## Keep private products out

Don't name or describe the company's private products, internal services or customers, or the people who reported a problem. That applies to pull request titles and descriptions, commit messages, review replies, issues, docs and code comments. Internal tickets, chat threads, dashboards and analytics stay out too.

Explain a change through rorkdevice itself and the systems it talks to, such as the command that failed, the error it returned, the iOS, macOS or Windows version, and the Apple service involved. When a bug shows up in an app built on rorkdevice, describe the conditions that trigger it in rorkdevice, not the app or who hit it. Write "On some Windows 11 PCs, `SavePairRecord` fails with 183" rather than naming the app that failed to install.

## Work clean room

rorkdevice is developed clean room. Learn how a device or an Apple service behaves by running rorkdevice against it and from published documentation. You can also run another tool against the same device as a black box and compare the replies, as long as you don't read its code. Don't open, read, port or translate another implementation of these protocols in any language, Swift included, and don't ask a code-search or code-wiki service to summarize one. [Docs/CleanRoom.md](Docs/CleanRoom.md) lists the sources you can use and explains how to show in a pull request where a behavior came from.

## Write US English

Write code, identifiers, tests, docs, commit messages, pull request text and review replies in US English, such as color, behavior, license and canceled. CI runs [typos](https://github.com/crate-ci/typos) with the configuration in [`_typos.toml`](_typos.toml), which also rejects British spellings that typos accepts on its own. Names that come from an Apple API, a protocol or a published output format keep their spelling, such as `Task.isCancelled` and `RorkDeviceFailure.Code.cancelled`.

## Write plain prose

Pull request descriptions, review replies, commit messages, the README and doc comments are read by people who have none of your context. Write them as plain, short, complete sentences that a careful engineer would write, in the order the reader needs them.

- Open with the outcome. Say what was broken and how someone would notice, then what changes.
- Use words the reader already knows. Don't coin terms, and define one the first time if you can't avoid it.
- Don't write "label: explanation" fragments, clauses chained with semicolons, or dash-separated phrases in place of sentences. Use a list, a table or a heading only when the content has that shape, and don't add bold or headings to a short text beyond the section headings a pull request description needs.
- Leave out what the reader wouldn't miss, such as the steps you tried along the way.
- DocC fields such as `- Parameters:`, `- Returns:` and `- Throws:` are markup and stay. A doc comment on public API tells callers what they can rely on, such as what it returns, what it leaves out and when it throws. Other comments explain why the code exists or why an obvious alternative was rejected, not what the code does.

A pull request description opens with one or two plain sentences, at most 40 words, that say what the pull request does, with the number that measures it when there is one. The summary has no label, heading or bold, and it makes sense on its own to someone skimming the list of pull requests. The headings `## Problem`, `## Solution` and `## Verification` follow in that order, then an optional `## Notes`. Use no other headings and no bold run-in labels, and keep every required section even when it holds a single sentence. The [template](.github/pull_request_template.md) has this shape.

Problem says what was broken or missing, for whom, and how it showed up. Link the issue or report, and say enough that the text stands without the link. Solution says what changed and why it is done this way, and names the alternative you rejected when a reviewer needs it to decide. Verification says where the change was checked, such as the command, the device and its OS version, and what was seen, with its numbers. It never lists where the change was not checked. Notes holds rollout steps, follow-up pull requests and real limits of the change, such as an input it doesn't handle, each in one sentence.

Keep a description at or under 200 words, however large the change. Code blocks, pictures and table markup don't count. Give each section one to three sentences, and use a list only for parallel items, at most three to a section. Don't walk through the diff file by file, restate what the code already shows, or open points with bold lead-ins. Detail a reviewer might want belongs in the commit messages or the docs. The description never asks the reader to review, merge or decide anything, and never says who asked for the change or who decided what. Answer a review finding you decline where it was raised, not in the description, and keep review replies to one or two sentences.
