I'd like you to create a set of layouts for a git client.

I have a couple of requirements and I'd love to see how you're combining them smartly
into one design.

This is closely based on `lazygit` but with additions and changes related to my workflow.

To start with, we have a sidebar and a main area that shows the changes.

## Sidebar

It should show the modified files. There are ui elements to switch between a list view (just the modified files)
and a tree view (the files within the folder structure).
There are ui elemnts to filter for only staged, unstaged, new, deleted
There are ui elements to filter for file types (with a string like `*.rs, *.sql`)
There is a search field to search for a specific file

This UI also has a small button for each file that allows to stage / unstage. Right-click / context click will
offer other useful git options.

When files are selected, they appear in the diff view (will be explained below). It is possible to select multiple files
and only their changes appear in the diff view.
If folder / tree view is active, selecting a folder will show the diff for just the files in this folder
and its subfolders.

files have icons in this list for its type and its status

## Sidebar-top

The top of the sidebar allows switching between the file changes (what we described above) and other modes:

- file changes (just discussed)
- stashes: show the list of stashes, clicking them will show the stash contents
- branches: show the local branches. clicking them will show the branch contents
- commits: show the commits on the current branch. clicking a commit will show the contents

## Diff view

we show the changes in the file, very similar to how github displays it. this means

- there is a button to see "more context" above the visible hunk
- there is a button to see more context below the visible hunk
- individual hunks or lines can be changed
- for hunks, lines, or files, there is a comment button where we can add "review comments". These are kept in memory (explained later)
- it is possible to perform simple edits right in this view (in which case the current file is edited)
- the view can be split between single (just see the hunks) and split where we can see the old file on the left and the new on the right (like typical diff views)
- both views are syntax highlighted
- the diff view also has a search field to search for specific instances. if we type something in there,
  a right "result" sidebar appears with all the matches _in this diff_

## Window bar

The window bar has buttons for git actions, e.g. commit (which opens a commit dialog), push, etc

the window bar also has a "VIM" button that enables vim bindings. If they're enabled, it should
be possible to navigate the whole UI (everything) via bindings that mimic the `lazygit` bindings.

## Comments

When adding comments, they appear just like on github in a review as bubbles that I can delete again or edit again.
The window bar has a action to "Copy Comments" which will generate a "prompt" for the local AI
with detailed instructions on my comments:

- the comment contents
- the file in question
- the ilnes in questions
- a bit of surrounding code

so that I can paste it into a AI to have the comments applied
