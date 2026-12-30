" review.vim - annotate code, then hand the comments to a coding agent
if exists('g:loaded_review') | finish | endif
let g:loaded_review = 1

sign define ReviewComment text=>> texthl=Todo

function! s:Root() abort
  let l:from = (&buftype ==# '' && expand('%') !=# '' ? expand('%:p:h') : getcwd())
  let l:from = escape(resolve(l:from), ' ,;') . ';'
  let l:dir = finddir('.git', l:from)
  if l:dir !=# '' | return fnamemodify(l:dir, ':p:h:h') | endif
  let l:file = findfile('.git', l:from)   " worktrees and submodules
  return l:file !=# '' ? fnamemodify(l:file, ':p:h') : getcwd()
endfunction

function! s:Load(root) abort
  let l:f = a:root . '/.review.json'
  return filereadable(l:f) ? json_decode(join(readfile(l:f), "\n")) : []
endfunction

function! s:Save(root, items) abort
  call writefile([json_encode(a:items)], a:root . '/.review.json')
endfunction

" Path of a buffer relative to the repo root, or '' if it isn't a repo file
function! s:Rel(root, buf) abort
  if getbufvar(a:buf, '&buftype') !=# '' || bufname(a:buf) ==# '' | return '' | endif
  let l:full = resolve(fnamemodify(bufname(a:buf), ':p'))
  return stridx(l:full, a:root . '/') == 0 ? strpart(l:full, len(a:root) + 1) : ''
endfunction

" If the code moved, follow it to the nearest identical line
function! s:Locate(c, lines) abort
  let l:size = a:c.end - a:c.line
  for l:off in range(0, len(a:lines))
    for l:n in [a:c.line - l:off, a:c.line + l:off]
      if l:n >= 1 && l:n <= len(a:lines) && a:lines[l:n - 1] ==# a:c.code
        let a:c.line = l:n
        let a:c.end = l:n + l:size
        let a:c.stale = 0
        return
      endif
    endfor
  endfor
  let a:c.stale = 1
endfunction

function! s:Draw(buf, items, rel) abort
  call sign_unplace('review', {'buffer': a:buf})
  for l:c in a:items
    if l:c.file ==# a:rel
      call sign_place(l:c.id, 'review', 'ReviewComment', a:buf, {'lnum': l:c.line})
    endif
  endfor
endfunction

" Signs move as you edit, so copy their positions back into the comments
function! s:Sync(root, items) abort
  let l:rel = s:Rel(a:root, bufnr('%'))
  if l:rel ==# '' | return | endif
  for l:s in sign_getplaced(bufnr('%'), {'group': 'review'})[0].signs
    for l:c in a:items
      if l:c.id == l:s.id && l:c.file ==# l:rel
        let l:c.end += l:s.lnum - l:c.line
        let l:c.line = l:s.lnum
        let l:c.code = getline(l:s.lnum)
      endif
    endfor
  endfor
endfunction

" Returns [root, relative path, comments] for the current buffer
function! s:Context() abort
  let l:root = s:Root()
  let l:items = s:Load(l:root)
  call s:Sync(l:root, l:items)
  return [l:root, s:Rel(l:root, bufnr('%')), l:items]
endfunction

function! s:IndexAt(items, rel, lnum) abort
  for l:i in range(len(a:items))
    let l:c = a:items[l:i]
    if l:c.file ==# a:rel && a:lnum >= l:c.line && a:lnum <= l:c.end
      return l:i
    endif
  endfor
  return -1
endfunction

" Add or edit a comment in a scratch buffer with full editing capabilities.
" :w (or q) saves and closes, :q! discards, saving an empty comment deletes it.
function! s:Add(first, last) abort
  let [l:root, l:rel, l:items] = s:Context()
  if l:rel ==# '' | echoerr 'review: not a file inside the repo' | return | endif
  let l:codebuf = bufnr('%')
  let l:i = s:IndexAt(l:items, l:rel, a:first)
  " Open (or reuse) the comment buffer
  let l:buf = bufnr('review://comment')
  if l:buf > 0 && bufloaded(l:buf)
    if bufwinnr(l:buf) > 0
      execute bufwinnr(l:buf) . 'wincmd w'
    else
      execute 'belowright sbuffer' l:buf
    endif
  else
    belowright split
    enew
  endif
  if bufname('%') !=# 'review://comment' | file review://comment | endif
  setlocal buftype=acwrite bufhidden=wipe noswapfile
  let &l:statusline = '[review comment] q or :w = save, :q! = discard, empty = delete'
  silent! %delete _
  let l:existing = l:i >= 0 ? l:items[l:i].text : ''
  if l:existing !=# '' | call setline(1, split(l:existing, "\n")) | endif
  let b:review_pending = {'root': l:root, 'rel': l:rel, 'items': l:items,
        \ 'index': l:i, 'first': a:first, 'last': a:last,
        \ 'code': getbufline(l:codebuf, a:first)[0], 'codebuf': l:codebuf}
  setlocal nomodified
  nnoremap <buffer> <silent> q :w<CR>
  startinsert
endfunction

function! s:Commit() abort
  if !exists('b:review_pending') | return | endif
  let l:pending = b:review_pending
  let l:lines = getline(1, '$')
  while !empty(l:lines) && l:lines[0] ==# '' | call remove(l:lines, 0) | endwhile
  while !empty(l:lines) && l:lines[-1] ==# '' | call remove(l:lines, -1) | endwhile
  let l:items = l:pending.items
  if empty(l:lines)
    if l:pending.index >= 0
      call remove(l:items, l:pending.index)
      echo 'review: deleted'
    else
      echo 'review: nothing to save'
    endif
  elseif l:pending.index >= 0
    let l:items[l:pending.index].text = join(l:lines, "\n")
    echo 'review: saved'
  else
    let l:id = max(map(copy(l:items), 'v:val.id')) + 1
    call add(l:items, {'id': l:id, 'file': l:pending.rel,
          \ 'line': l:pending.first, 'end': l:pending.last,
          \ 'code': l:pending.code, 'text': join(l:lines, "\n")})
    echo 'review: saved'
  endif
  call s:Save(l:pending.root, l:items)
  call s:Draw(l:pending.codebuf, l:items, l:pending.rel)
  setlocal nomodified
  silent! close
endfunction

function! s:Delete() abort
  let [l:root, l:rel, l:items] = s:Context()
  let l:i = s:IndexAt(l:items, l:rel, line('.'))
  if l:i < 0 | echo 'review: no comment here' | return | endif
  call remove(l:items, l:i)
  call s:Save(l:root, l:items)
  call s:Draw(bufnr('%'), l:items, l:rel)
  echo 'review: deleted'
endfunction

" Load comments and bring line numbers up to date with buffers/disk
function! s:Fresh() abort
  let [l:root, l:rel, l:items] = s:Context()
  for l:c in l:items
    let l:path = l:root . '/' . l:c.file
    let l:buf = bufnr('^' . l:path . '$')
    let l:lines = l:buf > 0 && bufloaded(l:buf) ? getbufline(l:buf, 1, '$')
          \ : filereadable(l:path) ? readfile(l:path) : []
    call s:Locate(l:c, l:lines)
  endfor
  call s:Save(l:root, l:items)
  return [l:root, l:items]
endfunction

function! s:List() abort
  let [l:root, l:items] = s:Fresh()
  call setqflist(map(copy(l:items), {_, c -> {'filename': l:root . '/' . c.file,
        \ 'lnum': c.line, 'text': substitute(c.text, "\n", ' / ', 'g')}}))
  copen
endfunction

function! s:Export() abort
  let [l:root, l:items] = s:Fresh()
  if empty(l:items) | echo 'review: no comments' | return | endif
  call sort(l:items, {a, b -> a.file ==# b.file ? a.line - b.line : a.file ># b.file ? 1 : -1})
  let l:out = []
  let l:n = 0
  for l:c in l:items
    let l:n += 1
    let l:where = l:c.file . ':' . l:c.line . (l:c.end > l:c.line ? '-' . l:c.end : '')
    call add(l:out, l:n . '. ' . l:where . (l:c.stale ? ' (code has changed)' : ''))
    call add(l:out, '   Code: ' . trim(l:c.code))
    let l:clines = split(l:c.text, "\n")
    call add(l:out, '   Comment: ' . l:clines[0])
    call extend(l:out, map(l:clines[1:], '"            " . v:val'))
    call add(l:out, '')
  endfor
  call writefile(l:out, l:root . '/.review.md')
  if has('clipboard') | call setreg('+', join(l:out, "\n")) | endif
  echo 'review: wrote ' . l:n . ' comment(s) to ' . l:root . '/.review.md'
endfunction

function! s:Clear() abort
  let l:root = s:Root()
  if confirm('Delete all review comments?', "&Yes\n&No", 2) != 1 | return | endif
  call delete(l:root . '/.review.json')
  call delete(l:root . '/.review.md')
  for l:b in getbufinfo({'bufloaded': 1})
    call sign_unplace('review', {'buffer': l:b.bufnr})
  endfor
endfunction

function! s:OnRead() abort
  let l:root = s:Root()
  let l:rel = s:Rel(l:root, bufnr('%'))
  if l:rel ==# '' | return | endif
  let l:items = s:Load(l:root)
  for l:c in l:items
    if l:c.file ==# l:rel | call s:Locate(l:c, getline(1, '$')) | endif
  endfor
  call s:Save(l:root, l:items)
  call s:Draw(bufnr('%'), l:items, l:rel)
endfunction

function! s:OnWrite() abort
  let [l:root, l:rel, l:items] = s:Context()
  if l:rel !=# '' && !empty(l:items) | call s:Save(l:root, l:items) | endif
endfunction

augroup review
  autocmd!
  autocmd BufReadPost * if filereadable(s:Root() . '/.review.json') | call s:OnRead() | endif
  autocmd BufWritePost * if filereadable(s:Root() . '/.review.json') | call s:OnWrite() | endif
  autocmd BufWriteCmd review://comment call s:Commit()
augroup END

command! -range ReviewAdd call s:Add(<line1>, <line2>)
command! ReviewDelete call s:Delete()
command! ReviewList call s:List()
command! ReviewExport call s:Export()
command! ReviewClear call s:Clear()

nnoremap <leader>ca :ReviewAdd<CR>
xnoremap <leader>ca :ReviewAdd<CR>
nnoremap <leader>cd :ReviewDelete<CR>
nnoremap <leader>cl :ReviewList<CR>
nnoremap <leader>ce :ReviewExport<CR>
