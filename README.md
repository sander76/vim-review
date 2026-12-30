# review.vim

Annotate code while reviewing, then hand the comments to a coding agent.

`review.vim` is a small Vim plugin for leaving review comments directly in your
buffers. Comments show up as `>>` signs in the gutter, are stored in a single
`.review.json` at the repo root, and can be exported as a Markdown document
that is ready to paste to a coding agent (or a human) as a fix list.

## Features

- Add comments on a line or visual range (`<leader>ca`); comments are written
  in a scratch buffer, so you have full Vim/Neovim editing capabilities
  (multiline, formatting, paste, etc.). `q` or `:w` saves, `:q!` discards, and
  saving an empty comment deletes it
- Comments are anchored to the quoted code, so line numbers keep themselves
  up to date as the code moves (edits in open buffers, or re-anchoring against
  files on disk)
- List all comments in the quickfix window (`<leader>cl`)
- Export a numbered review document to `.review.md` and the clipboard
  (`<leader>ce`), with file:line ranges, quoted code, and a note when the
  surrounding code has changed
- Delete a comment under the cursor (`<leader>cd`) or clear everything
  (`:ReviewClear`)

## Usage

| Command | Key | Action |
|---|---|---|
| `:ReviewAdd` (range) | `<leader>ca` | Add or edit a comment |
| `:ReviewDelete` | `<leader>cd` | Delete comment under cursor |
| `:ReviewList` | `<leader>cl` | Show all comments in quickfix |
| `:ReviewExport` | `<leader>ce` | Write `.review.md` + copy to clipboard |
| `:ReviewClear` | | Delete all comments (with confirmation) |

## Install

With a plugin manager of your choice, e.g. vim-plug:

```vim
Plug 'you/vim-review'
```

Or just source `review.vim` directly.

## How it works

Comments are stored in `.review.json` at the repository root. Because Vim
signs follow text as you edit, the plugin syncs sign positions back into the
stored comments on every operation. For files not open in an editor, it
searches near the recorded line for the exact quoted code line to re-anchor
the comment, and marks it stale if it can't be found.
