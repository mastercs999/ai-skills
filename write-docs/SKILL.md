---
name: write-docs
description: Use when writing or updating documentation for car-tracker — README, docs pages, feature or API docs, setup guides, or when code changes need matching doc changes.
---

# Writing documentation

* Less is more — keep docs concise and to the point
* Capture all the necessary facts and decisions, but avoid unnecessary verbosity
* Decisions should also state why
* Don't preserve the history, previous states or what changed. Always state the current state of the system.
* Don't repeat information - reference if needed.
* Use mermaid for diagrams
* Avoid changing unrelated docs unless needed - don't rephrase the same content - it creates noise when reviewing diff
* Prefer structured content over long paragraphs. Use headings, lists, tables, and diagrams to convey information clearly.
* Use rather simple and technical language. Avoid complex sentences, difficult vocabulary and jargon.
* Use English - except the [user guide](../../../docs/5-user-guide/README.md), which is in Czech for the mechanic

## Where docs live

* Documentation lives in docs folder
* Readme contains project overview, setup instructions, quick start. 

## Structure

* Use markdown - md files
* One file per topic
* File should be of reasonable length. If too long, split it into multiple files
* Content should reference other docs files when appropriate, rather than repeating information
* Use hieararchical structure (1.2.3.4) for files and in the root one maintain TOC. Reorganize files if needed. 

