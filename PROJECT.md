# Cormac Product Overview

## Product Summary

Cormac is a native macOS workspace for command-line software work. It brings
terminals, coding agents, files, editors, diffs, browsers, search, and project
context into one organized app so engineers can keep their working state visible
instead of scattering it across many windows.

The product is designed for people who spend most of their day moving between a
terminal, source files, documentation, version control, and AI coding assistants.
Cormac gives that work a persistent, visual structure: each project or task lives
in a workspace, and each workspace contains cards for the active tools and
contexts needed to make progress.

## Product Positioning

Cormac is not a general IDE, a terminal-only multiplexer, or a chatbot wrapper.
It is a command-line-first workspace manager for modern software workflows.

The product sits between three categories:

- Terminal emulators and terminal multiplexers, which are fast but often hide
  surrounding context.
- Code editors and IDEs, which are excellent for source files but can make
  terminal-heavy or agent-heavy workflows feel secondary.
- AI coding tools, which can be powerful but often live outside the rest of the
  working environment.

Cormac's product promise is simple: keep the command line at the center while
making the rest of the work visible, navigable, and actionable.

## Target Users

### Primary Users

Software engineers who regularly use terminal workflows, local repositories,
Git, documentation, and AI coding agents.

They likely:

- Work across several repositories or tasks in a day.
- Run build, test, lint, and debugging commands from the terminal.
- Use coding agents for implementation, review, explanation, or exploration.
- Need to inspect files, diffs, documentation, and command output in parallel.
- Care about speed, low friction, keyboard control, and persistent workspace
  state.

### Secondary Users

Technical product owners, engineering managers, developer advocates, and support
engineers who need to inspect project state, review command output, follow agent
activity, or reproduce a development workflow without constantly switching
between apps.

## User Problems

### Context Is Fragmented

Developers often spread one task across a terminal, editor, browser tabs, file
manager, Git UI, notes, and one or more AI agents. The actual state of the work
is distributed across too many places.

Cormac turns that state into a visible workspace where related cards stay
together.

### Agent Work Is Hard To Supervise

Coding agents can run for a while, ask for permission, produce partial work, or
need follow-up prompts. When agent sessions are buried in terminals or separate
apps, users miss important moments and lose track of which session belongs to
which project.

Cormac gives agents dedicated cards, attention states, notifications, and
workspace context.

### Terminal Output Is Valuable But Ephemeral

Command output often contains the most important clues in a task: failed tests,
stack traces, build logs, paths, generated files, or next actions. Traditional
terminal workflows make it easy to lose, cover, or separate that output from the
files and decisions it informs.

Cormac treats terminal output as workspace content that can be searched,
reviewed, bookmarked, and paired with other cards.

### Switching Costs Break Flow

Moving between windows interrupts working memory. Even small actions like
checking a file tree, opening a diff, asking an agent, or finding a browser tab
create friction when each action lives in a separate app.

Cormac reduces the number of places a user has to look.

## Product Principles

### Terminal First

The terminal is a primary surface, not an embedded afterthought. The product
should feel natural to users who are most comfortable with shells, CLIs, and
keyboard-driven workflows.

### Context Stays Together

Related work should remain grouped by workspace. A user should be able to leave a
task and return later without reconstructing the mental model from scratch.

### Agents Are Teammates In The Workspace

Agent activity should be visible, attributable, and easy to act on. Users should
know which agent needs attention, what it is doing, and how to continue the
conversation.

### Density With Clarity

Cormac should support information-dense work without becoming visually noisy.
Cards should be compact, predictable, and scannable.

### Native Mac Feel

The app should feel like a serious macOS productivity tool: responsive, direct,
keyboard friendly, and integrated with system expectations.

## Core Product Concepts

### Workspace

A workspace is the top-level container for a project, investigation, review, or
topic. It can be tied to a folder and has its own cards, active selection,
workspace title, accent color, quick terminal state, and recent context.

Typical workspace examples:

- "Launch Review"
- "Payments API"
- "Bug Triage"
- "Docs Update"
- "Release Prep"

### Card

A card is a focused work surface inside a workspace. Cards can represent
terminals, coding-agent sessions, file lists, editors, diffs, browsers, images,
or PDFs.

Cards make it possible to keep many parts of a task visible without flattening
everything into one editor or one terminal buffer.

### Pane

Some cards can be split into panes. Panes allow a user to compare related
surfaces, keep multiple terminal sessions visible, or focus on parallel streams
of output within the same card.

### Active Context

Cormac keeps track of the active workspace, active card, and active pane. This
matters because commands, shortcuts, search, agent attention, and remote actions
should apply to the thing the user is actually working with.

## Feature Areas

## 1. Workspace Management

Cormac lets users create and switch between multiple workspaces. Each workspace
acts like a durable project surface.

Key user-facing capabilities:

- Create, close, reorder, and activate workspaces.
- Give workspaces human-readable names.
- Assign colors so different workspaces are visually recognizable.
- Attach a workspace to a project folder.
- Preserve workspace structure across sessions.
- Use workspace tabs to move quickly between tasks.

Product value:

- Users can separate unrelated work without opening separate app instances.
- Workspaces become reusable task containers.
- Users can keep long-running investigations alive while switching to urgent
  work.

## 2. Terminal Cards

Terminal cards are the center of Cormac. They provide shell access inside the
workspace alongside related context.

Key user-facing capabilities:

- Open multiple terminal cards.
- Keep terminal cards next to files, diffs, browsers, and agent sessions.
- Split terminal surfaces into panes.
- Insert commands from Cormac workflows and agent tools.
- Keep previous terminal context available through session history.
- Search or inspect terminal output when looking for relevant results.
- Use a quick terminal for temporary commands without disrupting the main card
  layout.

Product value:

- Developers can run commands without leaving the workspace.
- Command output becomes part of the task context.
- Multiple command streams can be kept organized by purpose.

## 3. Coding Agent Cards

Coding-agent cards provide a native place for AI coding assistants inside a
workspace. They make agent sessions visible and manageable next to the files and
commands they affect.

Key user-facing capabilities:

- Create a dedicated card for a coding agent.
- Start or resume an agent session from the workspace.
- Read agent conversation history in a structured transcript.
- Send prompts and follow-up instructions.
- See permission requests inside the agent card.
- Receive attention highlights or notifications when an agent needs input or has
  completed a meaningful step.
- Keep the agent session associated with the workspace and task it belongs to.

Product value:

- Users can supervise agent work without losing the rest of their context.
- Agent sessions become first-class project surfaces.
- Permission and completion events become harder to miss.

## 4. Agent Attention And Notifications

Cormac treats agent attention as a product workflow, not just a background
message.

Key user-facing capabilities:

- Highlight the relevant workspace, card, or pane when an agent needs attention.
- Surface permission prompts and questions.
- Show notifications for agent replies, idle states, denials, or stop events.
- Bring the user directly back to the relevant workspace and card.
- Use floating in-app notifications when the user wants Cormac-native prompts
  instead of standard macOS banners.

Product value:

- Users can run agents in parallel with more confidence.
- The app points the user to the exact place that needs a decision.
- Agent supervision becomes part of the workspace flow.

## 5. File And Folder Cards

File-list cards expose project files directly in the workspace.

Key user-facing capabilities:

- Browse project folders.
- Open files from the workspace.
- Open folders as cards.
- Use selection and keyboard navigation for repeated file work.
- Connect file browsing to terminals, editors, and diffs.

Product value:

- Users do not have to leave Cormac to inspect project structure.
- File context remains visible while commands or agents run.
- Common file actions can happen near the terminal output that motivated them.

## 6. Editor Cards

Editor cards let users inspect and edit files without leaving the workspace.

Key user-facing capabilities:

- Open source files or notes in a card.
- Navigate and edit text.
- See file context next to terminal output, agents, and diffs.
- Use keyboard-oriented navigation when enabled.

Product value:

- Lightweight edits and inspection can happen in place.
- Users can review a file while keeping command output visible.
- The workspace can cover many "look at this file" moments without requiring a
  full IDE context switch.

## 7. Git Diff Cards

Git diff cards give users a workspace-native way to review repository changes.

Key user-facing capabilities:

- Open repository diffs as cards.
- Review changed files and hunks.
- Stage, stash, discard, comment, or copy relevant summaries through supported
  actions.
- Navigate diffs with keyboard-friendly commands.

Product value:

- Change review sits next to the commands and agent turns that produced it.
- Users can move between implementation, verification, and review without
  changing apps.
- Agent-generated changes can be inspected in the same workspace where they were
  requested.

## 8. Browser Cards

Browser cards allow web context to live inside the workspace.

Key user-facing capabilities:

- Open documentation, issues, dashboards, or local web apps as cards.
- Navigate back and forward.
- Reload, search, and inspect pages in context.
- Keep web references visible next to commands and files.

Product value:

- Documentation and external references remain attached to the task.
- Users avoid losing relevant tabs among general browser activity.
- A workspace can include both local project state and external product context.

## 9. Image And PDF Cards

Image and PDF cards give visual artifacts a place in the workspace.

Key user-facing capabilities:

- Open images and PDFs.
- Zoom, inspect, and navigate visual material.
- Keep design references, screenshots, PDFs, or diagrams next to development
  work.

Product value:

- Visual requirements and outputs can stay next to implementation context.
- Users can compare screenshots or references while running commands or reviewing
  code.

## 10. Search

Search helps users find relevant context across the workspace.

Key user-facing capabilities:

- Search within an active card.
- Search within a workspace.
- Search across workspaces.
- Use search results to jump back into terminals, browser cards, files, or other
  relevant cards.

Product value:

- Workspace content becomes discoverable.
- Users can find old command output, file references, or browser context without
  manually scanning every card.

## 11. Command Palette

The command palette provides a fast way to find and execute product actions.

Key user-facing capabilities:

- Open common app actions from one search surface.
- Create new cards.
- Jump between entries.
- Open recent folders.
- Reach workspace and navigation commands.
- Use keyboard shortcuts for common actions.

Product value:

- Users can operate the app without memorizing every menu.
- Power users get a fast, low-friction control surface.
- Product complexity remains discoverable as the feature set grows.

## 12. Minimap And Workspace Overview

Cormac includes visual overview surfaces for navigating busy workspaces.

Key user-facing capabilities:

- Show a minimap for the current workspace.
- Show a workspace-level overview across cards.
- Select cards from a compact visual representation.
- Keep orientation when many cards or panes are open.

Product value:

- Dense workflows remain navigable.
- Users can quickly return to the right card.
- Large workspaces feel organized instead of sprawling.

## 13. Quick Terminal

The quick terminal is a temporary command surface that belongs to the current
workspace.

Key user-facing capabilities:

- Open a slide-up terminal for short-lived commands.
- Resize or close it without changing the main card strip.
- Keep it scoped to the active workspace.

Product value:

- Users can run a quick command without creating a permanent card.
- Main workspace layout remains stable.
- Short interruptions do not derail the task structure.

## 14. Session History

Cormac preserves useful terminal history from previous sessions.

Key user-facing capabilities:

- Review previous terminal output for a card.
- Copy the last detected command when useful.
- Reconnect with the state of a task after reopening the app.

Product value:

- Users can recover context after quitting or restarting.
- Important command output is less likely to disappear.
- Continuing a task becomes faster.

## 15. Keyboard And Vim-Oriented Workflows

Cormac supports keyboard-focused navigation and optional Vim-style bindings for
non-terminal cards.

Key user-facing capabilities:

- Use shortcuts for workspace, card, pane, search, palette, and terminal actions.
- Enable Vim-style movement for supported card types.
- Navigate file lists, browser cards, diff cards, image/PDF cards, and agent
  transcripts with keyboard-first commands.

Product value:

- Power users can stay in flow.
- Repeated actions become faster.
- The product can serve terminal-native users without forcing mouse-heavy
  workflows.

## 16. Themes And Visual Preferences

Cormac supports a customizable visual environment.

Key user-facing capabilities:

- Use bundled themes.
- Adjust visual styling and terminal preferences.
- Configure shortcuts, AI settings, general behavior, and notification style.

Product value:

- Users can adapt the app to long working sessions.
- Teams and individuals can tune density, readability, and ergonomics.

## 17. Agent And App Control From The Workspace

Cormac exposes user-facing control flows that let agents and terminal sessions
interact with the app intentionally.

Key user-facing capabilities:

- Let an agent open browser cards, navigate pages, or inspect browser state.
- Let an agent create relevant cards.
- Let an agent insert text into terminal cards when appropriate.
- Let a user or agent open files in Cormac from a workflow.

Product value:

- Agents can help manipulate the workspace instead of only describing what the
  user should do.
- The app becomes a shared operating surface for the user and their assistants.
- User context can be brought forward at the moment it is needed.

## Primary Workflows

### Workflow 1: Start A Project Session

1. The user opens or creates a workspace for a repository.
2. Cormac shows the folder context and an initial terminal card.
3. The user runs project commands, opens files, and adds cards as the task grows.
4. The workspace becomes the durable home for the task.

Desired outcome:

The user can begin work without assembling context across multiple apps.

### Workflow 2: Use An Agent On A Real Task

1. The user creates a coding-agent card in a project workspace.
2. The user gives the agent a task.
3. The agent works while the user keeps terminal output, diffs, and files nearby.
4. Cormac highlights the agent card when it needs a decision.
5. The user reviews changes and continues the task in the same workspace.

Desired outcome:

Agent work feels supervised, contextual, and connected to the local project.

### Workflow 3: Investigate A Failure

1. The user runs a failing command in a terminal card.
2. The user opens relevant files, docs, and diffs as cards.
3. The user searches terminal output and workspace context.
4. The user uses an agent card for explanation, patch suggestions, or next steps.
5. The user verifies the fix in the terminal and reviews the diff.

Desired outcome:

The full investigation remains visible and recoverable.

### Workflow 4: Review Work Before Shipping

1. The user opens a release or review workspace.
2. The workspace contains terminal checks, a Git diff, files, and any relevant
   agent conversation.
3. The user moves through the cards, stages or comments on changes, and runs
   final commands.
4. The user keeps output and decisions together until the review is done.

Desired outcome:

Review work is structured, repeatable, and less dependent on memory.

## Product Experience Requirements

### The First Screen Should Be Useful

When Cormac opens, the user should immediately see a workspace that can run
commands or restore their previous work. Empty states should help the user create
useful cards quickly.

### Cards Should Be Predictable

Each card should have a clear identity, stable controls, and understandable
status. Users should always know what kind of card they are looking at and what
actions are available.

### Agent States Should Be Obvious

When an agent is idle, busy, waiting for approval, failed, or complete, that
state should be visible without requiring the user to parse a long transcript.

### Workspace Navigation Should Scale

Cormac should remain usable when a workspace contains several cards and multiple
workspaces are open. Search, minimaps, tabs, and keyboard shortcuts should help
the user stay oriented.

### Context Should Be Recoverable

Users should be able to return to a workspace and understand what was happening.
Titles, session history, recent files, command output, and agent transcripts all
contribute to this continuity.

## Differentiators

### Cormac Makes Agents Spatial

Agent sessions are not hidden in a chat sidebar or a terminal scrollback. They
become visible workspace cards that can sit next to the evidence, files, and
commands they affect.

### Cormac Makes Terminal Work Persistent

Terminal sessions are placed inside durable workspaces with surrounding product
context. The terminal remains central, but it is no longer isolated.

### Cormac Combines Project Surfaces

The product supports terminal, agent, file, editor, diff, browser, and media
surfaces in one workspace model. Users can compose the environment that fits the
task.

### Cormac Is Built For Repeated Daily Use

The design favors compact controls, keyboard access, familiar macOS behavior,
and stable layouts over marketing-style presentation or novelty UI.

## Product Boundaries

Cormac should not try to replace every tool in a developer's workflow.

It should not become:

- A full IDE competing feature-for-feature with large editors.
- A generic browser replacement.
- A task management system.
- A cloud agent platform.
- A document management system.

Instead, Cormac should focus on being the local workspace where command-line
software work, agents, and project context meet.

## Success Metrics

Useful product-level signals include:

- Users create multiple workspaces and return to them.
- Users keep more than one card type open during real tasks.
- Users run coding-agent cards and respond to agent attention events.
- Users use search, command palette, quick terminal, or minimap during dense
  sessions.
- Users report less window switching during terminal-heavy work.
- Users can resume a task after reopening Cormac without reconstructing context.

## Product Narrative

Cormac is for the part of software work where the truth is spread across shells,
files, diffs, docs, and increasingly AI agents. It gives that work a home.

Instead of treating the terminal as a floating window and the agent as a separate
conversation, Cormac brings them into a shared workspace. A user can run a test,
inspect the file tree, review a diff, open documentation, ask an agent, and keep
all of it visible as one task.

The product should feel calm, dense, and competent. It should help users hold
more context with less effort. The best version of Cormac is the app an engineer
opens at the start of a serious task and keeps open until the work is done.
