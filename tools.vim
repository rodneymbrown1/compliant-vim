"##############################################################################
"  COMPLIANT-VIM  |  tools.vim  |  OPTIONAL SECOND FILE  |  OFFLINE  |  VIM 8.0+
"
"  WHAT THIS FILE IS
"    Editing tools written from scratch in plain Vimscript: settings, remaps,
"    a fuzzy file/grep picker, pinned files, an undo-tree viewer, a small git
"    status buffer, tags navigation. Paste it BELOW vimrc (same ~/.vimrc), or
"    save it and add   source /path/to/tools.vim   after the vimrc content.
"    vimrc works without it. Type :Keys for the cheat sheet.
"
"  WHAT THIS FILE DOES (security reviewers: grep to confirm)
"    - Runs these external programs, only on an explicit key/command, always
"      with shellescape()d arguments:  find  grep  git  ctags  chmod  base64
"      (grep -nE 'system\(|systemlist\(' tools.vim)
"    - Copying (y, Space y, Space cb...) prints the text, base64-encoded, to your
"      own terminal (/dev/tty) as an OSC 52 escape. Nothing leaves your session
"      except through your terminal and only when you yank.
"    - Creates files only under ~/.vim/undo and ~/.cache/compliant-vim (0700):
"      undo history, pinned-file lists, tags. Delete them any time.
"    - Changes key mappings and editing settings. Listed in :Keys.
"
"  WHAT THIS FILE DOES NOT DO
"    - NO network, NO plugins, NO :python/:lua/:ruby, NO eval, NO background
"      processes (no job_start), NO sudo, NO package manager, NO downloads.
"    - Nothing runs on startup except settings and mapping definitions.
"
"  Each section replicates the BEHAVIOR of a well-known open source tool by
"  describing it in Vimscript. No third-party code is included.
"##############################################################################

" ---- knobs -----------------------------------------------------------------
let s:transparent  = 0      " 1 = no background color (terminal's own shows through)
let s:yank_all     = 1      " 1 = every y also copies to the desktop clipboard (OSC 52)
let s:mouse        = 1      " 1 = mouse works inside vim (selecting there skips line numbers)
let s:block_cursor = 0      " 1 = block cursor in insert mode too
let s:mark_slots   = 4      " pinned files, jump with the keys below
let s:mark_keys    = ['<leader>1', '<leader>2', '<leader>3', '<leader>4']
                            " Ctrl-h/t/n/s clash with Backspace/Tab/Enter/XOFF in
                            " terminals, so leader+digit is the default
let s:find_skip    = ['.git', 'node_modules', 'build', 'dist', 'target', '.cache']
let s:src_ft       = ['c', 'cpp', 'java', 'javascript', 'typescript', 'rust', 'go',
  \ 'python', 'sh', 'lua', 'cs', 'php', 'swift', 'kotlin', 'scala']
" -----------------------------------------------------------------------------

let s:self = expand('<sfile>:p')

" ===========================================================================
"  small helpers
" ===========================================================================
function! s:Err(msg) abort
  echohl ErrorMsg | echom a:msg | echohl None
endfunction

function! s:CacheDir() abort
  let l:d = expand('~/.cache/compliant-vim')
  if !isdirectory(l:d) | call mkdir(l:d, 'p', 0700) | endif
  return l:d
endfunction

" a dir for the current buffer's file, else the cwd
function! s:Dir() abort
  let l:d = expand('%:p:h')
  return (&buftype ==# '' && l:d !=# '' && isdirectory(l:d)) ? l:d : getcwd()
endfunction

" open a throwaway buffer: s:Scratch('name', lines, 'filetype')
function! s:Scratch(name, lines, ft) abort
  botright new
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted nowrap
  setlocal nonumber norelativenumber nolist colorcolumn= foldcolumn=0
  silent! execute 'file ' . fnameescape(a:name)
  call setline(1, a:lines)
  if a:ft !=# '' | let &l:filetype = a:ft | endif
  setlocal nomodifiable
  nnoremap <silent> <buffer> q :close<CR>
endfunction

" ===========================================================================
"  1. SETTINGS  (the video's `set.lua`)
" ===========================================================================
let mapleader = ' '
set hidden nowrap
set tabstop=4 softtabstop=4 shiftwidth=4 expandtab smartindent
set nobackup nowritebackup noswapfile
" Vim older than 9.0.1121 (e.g. RHEL 8) has no CurSearch group to mark the
" current match, so n / N mark it themselves. (incsearch / hlsearch and the
" :s preview live in vimrc, so they work without this file.)

function! s:CurMatchClear() abort
  if get(w:, 'cv_cur', -1) > 0 | silent! call matchdelete(w:cv_cur) | endif
  let w:cv_cur = -1
endfunction

function! s:Next(key, count)
  try
    execute 'normal! ' . a:count . a:key . 'zzzv'
  catch
    echohl ErrorMsg | echo substitute(v:exception, '^Vim\((\a*)\)\=:', '', '') | echohl None
    return
  endtry
  if !has('extra_search') || has('patch-9.0.1121') | return | endif
  call s:CurMatchClear()
  silent! let w:cv_cur = matchadd('IncSearch', (&ignorecase ? '\c' : '') . '\%#\%(' . @/ . '\)', 101)
  let w:cv_pos = getpos('.')
  augroup cvim_curmatch
    autocmd!
    autocmd CursorMoved,InsertEnter * if getpos('.') != get(w:, 'cv_pos', []) | call s:CurMatchClear() | autocmd! cvim_curmatch | endif
  augroup END
endfunction

set scrolloff=8 updatetime=50
set isfname+=@-@
set backspace=indent,eol,start wildmenu
if exists('+signcolumn') | set signcolumn=yes | endif

" persistent undo, so the undo tree survives restarts (the video drops backups for this)
if has('persistent_undo')
  let s:undodir = expand('~/.vim/undo')
  if !isdirectory(s:undodir) | silent! call mkdir(s:undodir, 'p', 0700) | endif
  if isdirectory(s:undodir)
    let &undodir = s:undodir
    set undofile
  endif
endif

if s:block_cursor && &term !~# 'linux'
  let &t_SI = "\<Esc>[2 q"
  let &t_SR = "\<Esc>[2 q"
endif

" transparent background (the video's `ColorMyPencils`). vimrc calls this
" after every :Theme change.
function! CvAfterTheme(p, H) abort
  " --- syntax coverage: separate the groups stock themes lump together
  call a:H('Conditional',  a:p.stmt,  '', 'bold')
  call a:H('Repeat',       a:p.stmt,  '', 'bold')
  call a:H('Exception',    a:p.stmt,  '', 'bold')
  call a:H('Keyword',      a:p.stmt,  '', '')
  call a:H('Label',        a:p.spec,  '', '')
  call a:H('Structure',    a:p.type,  '', 'bold')
  call a:H('StorageClass', a:p.type,  '', '')
  call a:H('Typedef',      a:p.type,  '', 'bold')
  call a:H('Define',       a:p.pre,   '', '')
  call a:H('Include',      a:p.pre,   '', 'bold')
  call a:H('Macro',        a:p.pre,   '', 'bold')
  call a:H('SpecialChar',  a:p.spec,  '', 'bold')
  call a:H('Tag',          a:p.spec,  '', '')
  call a:H('CvFunc',       a:p.func,  '', '')
  if s:transparent
    for l:g in ['Normal', 'NormalFloat', 'SignColumn', 'LineNr', 'EndOfBuffer', 'NonText']
      silent! execute 'hi ' . l:g . ' guibg=NONE ctermbg=NONE'
    endfor
  endif
endfunction
if exists('g:cvim_theme') && exists('*CvAfterTheme')
  " vimrc already applied a theme before we existed: re-run it so the hook fires
  silent! execute 'Theme ' . g:cvim_theme
endif

nnoremap <silent> <leader>pv :Ex<CR>
execute 'nnoremap <silent> <leader>R :source ' . fnameescape(s:self) . '<CR>'

" ===========================================================================
"  2. REMAPS  (the video's "best remaps of your lifetime")
" ===========================================================================
" move the selected lines, re-indenting as they go
xnoremap <silent> J :m '>+1<CR>gv=gv
xnoremap <silent> K :m '<-2<CR>gv=gv
" Tab / Shift-Tab in visual mode indent / dedent the selected lines and keep
" the selection, so repeated presses keep going. Dedent stops at column 0:
" enough Shift-Tabs flatten a nested block, and Tab then indents from there.
xnoremap <Tab> >gv
xnoremap <S-Tab> <gv
" Ctrl-/ toggles comments on the line (normal) or selected lines (visual).
" Terminals send Ctrl-/ as Ctrl-_, so map both.
function! s:ToggleComment(first, last) abort
  let l:cs = &commentstring
  if &filetype =~# '^\(c\|cpp\|java\|javascript\|typescript\|rust\|go\|cs\|php\|swift\|kotlin\|scala\)$'
    let l:cs = '// %s'
  elseif l:cs !~# '%s'
    let l:cs = '# %s'
  endif
  let [l:pre, l:post] = split(l:cs, '%s', 1)
  let l:pre_t = substitute(l:pre, '\s\+$', '', '')
  let l:post_t = substitute(l:post, '^\s\+', '', '')
  let l:lines = getline(a:first, a:last)
  let l:pat = '^\(\s*\)' . escape(l:pre_t, '\/.*$^~[]') . '\s\?\(.\{-}\)' . '\s\?' . escape(l:post_t, '\/.*$^~[]') . '$'
  let l:all = 1
  let l:min = 9999
  for l:l in l:lines
    if l:l =~# '^\s*$' | continue | endif
    if l:l !~# l:pat | let l:all = 0 | endif
    let l:min = min([l:min, strdisplaywidth(matchstr(l:l, '^\s*'))])
  endfor
  let l:i = a:first
  for l:l in l:lines
    if l:l =~# '^\s*$'
      let l:i += 1 | continue
    endif
    if l:all
      call setline(l:i, substitute(l:l, l:pat, '\1\2', ''))
    else
      let l:ind = matchstr(l:l, '^\s*')
      let l:body = strpart(l:l, len(l:ind))
      " comment at the shallowest indent so the block stays aligned
      let l:pad = repeat(' ', max([0, strdisplaywidth(l:ind) - l:min]))
      let l:ind0 = strpart(l:ind, 0, len(l:ind) - len(l:pad))
      let l:new = l:ind0 . l:pre_t . ' ' . l:pad . l:body . (l:post_t ==# '' ? '' : ' ' . l:post_t)
      call setline(l:i, l:new)
    endif
    let l:i += 1
  endfor
endfunction
nnoremap <silent> <C-_> :call <SID>ToggleComment(line('.'), line('.'))<CR>
xnoremap <silent> <C-_> :<C-u>call <SID>ToggleComment(line("'<"), line("'>"))<CR>gv
inoremap <silent> <C-_> <C-o>:call <SID>ToggleComment(line('.'), line('.'))<CR>
" J joins lines but the cursor stays put
nnoremap J mzJ`z
" half-page jumps and search hits keep the cursor centered
nnoremap <C-d> <C-d>zz
nnoremap <C-u> <C-u>zz
nnoremap <silent> n :<C-u>call <SID>Next('n', v:count1)<CR>
nnoremap <silent> N :<C-u>call <SID>Next('N', v:count1)<CR>
" paste over a selection without losing what you yanked
xnoremap <leader>p "_dP
" yank to the system clipboard: see section 2b below
" delete into the black hole register
nnoremap <leader>d "_d
xnoremap <leader>d "_d
" Ctrl-C leaves insert mode like Esc (also ends visual-block inserts cleanly)
inoremap <C-c> <Esc>
" Ex mode is never what you wanted
nnoremap Q <nop>
" quickfix / location list walking
nnoremap <silent> <C-k> :cnext<CR>zz
nnoremap <silent> <C-j> :cprev<CR>zz
nnoremap <silent> <leader>k :lnext<CR>zz
nnoremap <silent> <leader>j :lprev<CR>zz
" clear search highlights (they otherwise stay until you search again)
nnoremap <silent> <leader>h :nohlsearch<CR>
" substitute the word under the cursor across the file
nnoremap <leader>s :%s/\<<C-r><C-w>\>/<C-r><C-w>/gI<Left><Left><Left>

" ===========================================================================
"  2b. CLIPBOARD  (copy out of vim to your desktop: over ssh, inside tmux)
"     Uses OSC 52, a standard terminal escape code: vim prints the text
"     (base64) to YOUR terminal, which puts it on its clipboard. Needs a
"     terminal that allows it (iTerm2: Settings > General > Selection >
"     "Applications in terminal may access clipboard") and, in tmux,
"     `set -g set-clipboard on` (the tmux.conf here has it).
"     y              yank, and also copy to the desktop clipboard (knob below)
"     Space y / Y    always copy to the desktop clipboard
"     Space cb       copy as a fenced code block headed  path:lines  (for AI tools)
"     Space cp       copy  path:line       Space ca  copy the whole file
"     :Copy {cmd}    copy the output of any Ex command, e.g. :Copy clist
"     Space n        clean view: no numbers/tab marks (mouse-select in tmux)
"     Mouse: drag inside vim selects text only (no line numbers), then y.
" ===========================================================================
let s:osc_max = 100000
let s:force   = 0

function! s:Osc52(text) abort
  if a:text ==# '' | return | endif
  if len(a:text) > s:osc_max
    call s:Err('too big for the terminal clipboard (' . len(a:text) . ' bytes, limit ' . s:osc_max . ')')
    return
  endif
  if !executable('base64') | call s:Err('base64 not found') | return | endif
  let l:b = substitute(system('base64', a:text), '\n', '', 'g')
  if v:shell_error | call s:Err('base64 failed') | return | endif
  try
    call writefile(["\e]52;c;" . l:b . "\x07"], get(g:, 'cvim_osc_tty', '/dev/tty'), 'b')
  catch
    call s:Err('cannot write to the terminal') | return
  endtry
  let @" = a:text
  echo 'copied ' . len(a:text) . ' bytes to the clipboard'
endfunction

" the register text of a yank, as it would paste
function! s:EventText() abort
  return join(v:event.regcontents, "\n") . (v:event.regtype ==# 'V' ? "\n" : '')
endfunction

function! s:Force() abort
  let s:force = 1
  return ''
endfunction

if exists('##TextYankPost')
  augroup cvim_clip
    autocmd!
    autocmd TextYankPost * if v:event.operator ==# 'y' && (s:yank_all || s:force)
      \ && (v:event.regname ==# '' || v:event.regname =~# '["+*]')
      \ | let s:force = 0 | call s:Osc52(s:EventText()) | endif
  augroup END
endif

" Space y is "always copy", even with the knob off
let s:cb = has('clipboard') ? '"+' : ''
execute 'nnoremap <expr> <leader>y <SID>Force() . "' . s:cb . 'y"'
execute 'xnoremap <expr> <leader>y <SID>Force() . "' . s:cb . 'y"'
execute 'nnoremap <expr> <leader>Y <SID>Force() . "' . s:cb . 'Y"'

function! s:Where() abort
  return fnamemodify(expand('%'), ':.')
endfunction

" lines a:a..a:b as a fenced code block headed with file and line range
function! s:CopyBlock(a, b) abort
  let l:hdr = (expand('%') ==# '' ? '[No Name]' : s:Where()) . ':' . a:a . (a:b > a:a ? '-' . a:b : '')
  call s:Osc52(l:hdr . "\n```" . &filetype . "\n" . join(getline(a:a, a:b), "\n") . "\n```\n")
endfunction
command! -range CopyBlock call s:CopyBlock(<line1>, <line2>)
nnoremap <silent> <leader>cb :CopyBlock<CR>
xnoremap <silent> <leader>cb :CopyBlock<CR>
nnoremap <silent> <leader>cp :call <SID>Osc52(<SID>Where() . ':' . line('.'))<CR>
nnoremap <silent> <leader>ca :call <SID>Osc52(join(getline(1, '$'), "\n") . "\n")<CR>

" :Copy clist / :Copy ls / :Copy messages
command! -nargs=1 -complete=command Copy call s:Osc52(substitute(execute(<q-args>), '^\n', '', ''))

" clean view: the numbers, tab marks and sign column are what pollute a
" terminal/tmux selection. Space n toggles them for this window.
function! s:Clean() abort
  if exists('w:cvim_clean')
    let [&l:number, &l:relativenumber, &l:list, &l:colorcolumn] = w:cvim_clean
    silent! let &l:signcolumn = w:cvim_sign
    unlet w:cvim_clean w:cvim_sign
  else
    let w:cvim_clean = [&l:number, &l:relativenumber, &l:list, &l:colorcolumn]
    let w:cvim_sign = exists('&signcolumn') ? &l:signcolumn : ''
    setlocal nonumber norelativenumber nolist colorcolumn=
    silent! setlocal signcolumn=no
  endif
endfunction
nnoremap <silent> <leader>n :call <SID>Clean()<CR>

" the mouse: a drag inside vim selects text only, with no line numbers.
" ttymouse=sgr keeps clicks working past column 223 (needed in tmux).
if s:mouse && has('mouse')
  set mouse=a
  silent! set ttymouse=sgr
endif

function! s:Chmod() abort
  let l:f = expand('%:p')
  if &buftype !=# '' || l:f ==# '' || !filereadable(l:f)
    call s:Err('save the file first') | return
  endif
  call system('chmod +x ' . shellescape(l:f))
  echo 'chmod +x ' . fnamemodify(l:f, ':~')
endfunction
nnoremap <silent> <leader>x :call <SID>Chmod()<CR>

" ===========================================================================
"  3. FUZZY PICKER  (replaces telescope: git files, all files, grep)
"     Ctrl-p / Space ff git files (fast) | Space fa / Space pf all files
"     | Space ps grep prompt -> quickfix. In netrw the pickers search the
"     directory netrw is showing, not just the cwd.
"     In the picker: type to filter, Ctrl-n/Ctrl-p or Down/Up move, Enter opens,
"     Esc cancels. Vim 8.0 has no matchfuzzy(), so matching is done here.
" ===========================================================================
let s:cache = {}

function! s:Fresh(key) abort
  return has_key(s:cache, a:key) && localtime() - s:cache[a:key].t < 30
endfunction

" where to search: the directory netrw is showing, else the cwd
function! s:Root() abort
  return &filetype ==# 'netrw' ? get(b:, 'netrw_curdir', getcwd()) : getcwd()
endfunction

function! s:FindFiles(root) abort
  let l:key = 'find|' . a:root
  if !s:Fresh(l:key)
    let l:cmd = 'cd ' . shellescape(a:root) . ' && find . -type f'
    for l:s in s:find_skip
      let l:cmd .= ' -not -path ' . shellescape('*/' . l:s . '/*')
    endfor
    let l:out = systemlist(l:cmd . ' 2>/dev/null | head -n 100000')
    let s:cache[l:key] = {'t': localtime(), 'l': map(l:out, 'v:val[2:]')}
  endif
  return s:cache[l:key].l
endfunction

function! s:GitFiles(root) abort
  let l:key = 'git|' . a:root
  if !s:Fresh(l:key)
    let l:out = systemlist('cd ' . shellescape(a:root) . ' && git ls-files -co --exclude-standard 2>/dev/null')
    if v:shell_error | return s:FindFiles(a:root) | endif
    let s:cache[l:key] = {'t': localtime(), 'l': l:out}
  endif
  return s:cache[l:key].l
endfunction

" subsequence score: consecutive runs, word starts and basename hits win
function! s:Score(s, pat) abort
  let l:s = tolower(a:s)
  let l:sc = 0 | let l:si = 0 | let l:prev = -2
  for l:c in split(a:pat, '\zs')
    let l:i = stridx(l:s, l:c, l:si)
    if l:i < 0 | return -1 | endif
    let l:sc += 1
    if l:i == l:prev + 1 | let l:sc += 5 | endif
    if l:i == 0 || l:s[l:i - 1] =~# '[/_.\- ]' | let l:sc += 3 | endif
    let l:prev = l:i | let l:si = l:i + 1
  endfor
  if stridx(l:s, a:pat, strridx(l:s, '/') + 1) >= 0 | let l:sc += 10 | endif
  return l:sc * 10 - strlen(l:s)
endfunction

function! s:ByScore(a, b) abort
  return a:a[0] == a:b[0] ? 0 : (a:a[0] > a:b[0] ? -1 : 1)
endfunction

function! s:Filter(items, q) abort
  let l:pat = tolower(substitute(a:q, '\s', '', 'g'))
  if l:pat ==# '' | return a:items[:199] | endif
  let l:re = join(map(split(l:pat, '\zs'), 'escape(v:val, "\\.*$^~[]")'), '.\{-}')
  let l:m = filter(copy(a:items), 'v:val =~? l:re')[:1999]
  let l:pairs = map(l:m, '[s:Score(v:val, l:pat), v:val]')
  call sort(l:pairs, function('s:ByScore'))
  return map(l:pairs[:199], 'v:val[1]')
endfunction

function! s:Fuzzy(items, title, root) abort
  if empty(a:items) | call s:Err('nothing to pick from') | return | endif
  let l:back = win_getid()
  botright 12new
  let l:buf = bufnr('%')
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted nowrap
  setlocal nonumber norelativenumber nolist cursorline colorcolumn= signcolumn=no
  let &l:statusline = ' ' . a:title . '  (' . len(a:items) . ')'
  let l:q = '' | let l:sel = 0 | let l:res = [] | let l:pick = ''
  try
    while 1
      let l:res = s:Filter(a:items, l:q)
      let l:sel = max([0, min([l:sel, len(l:res) - 1])])
      setlocal modifiable
      silent %delete _
      call setline(1, empty(l:res) ? ['  (no match)'] : l:res)
      setlocal nomodifiable
      call cursor(l:sel + 1, 1)
      redraw
      echo '> ' . l:q
      try
        let l:c = getchar()
      catch /^Vim:Interrupt$/
        break
      endtry
      let l:k = type(l:c) == 0 ? nr2char(l:c) : l:c
      if l:k ==# "\<Esc>" || l:k ==# "\<C-c>"
        break
      elseif l:k ==# "\<CR>"
        if !empty(l:res) | let l:pick = l:res[l:sel] | endif
        break
      elseif l:k ==# "\<BS>" || l:k ==# "\<C-h>" || l:k ==# "\x7f"
        let l:q = substitute(l:q, '.$', '', '') | let l:sel = 0
      elseif l:k ==# "\<C-u>"
        let l:q = '' | let l:sel = 0
      elseif l:k ==# "\<C-n>" || l:k ==# "\<Down>" || l:k ==# "\<C-j>"
        let l:sel += 1
      elseif l:k ==# "\<C-p>" || l:k ==# "\<Up>" || l:k ==# "\<C-k>"
        let l:sel -= 1
      elseif type(l:c) == 0 && l:c >= 32
        let l:q .= l:k | let l:sel = 0
      endif
    endwhile
  finally
    silent! execute 'bwipeout! ' . l:buf
    call win_gotoid(l:back)
    redraw | echo ''
  endtry
  if l:pick !=# '' | execute 'edit ' . fnameescape(a:root ==# getcwd() ? l:pick : a:root . '/' . l:pick) | endif
endfunction

function! s:Grep(term) abort
  if a:term ==# '' | return | endif
  let l:cmd = 'grep -rnI'
  for l:s in s:find_skip
    let l:cmd .= ' --exclude-dir=' . shellescape(l:s)
  endfor
  let l:out = systemlist(l:cmd . ' -e ' . shellescape(a:term) . ' . 2>/dev/null | head -n 5000')
  if empty(l:out) | echo 'no matches for: ' . a:term | return | endif
  cgetexpr l:out
  copen
endfunction

command! Ff call s:Fuzzy(s:FindFiles(s:Root()), 'all files', s:Root())
command! Gf call s:Fuzzy(s:GitFiles(s:Root()), 'git files', s:Root())
command! -nargs=? Gr call s:Grep(<q-args> !=# '' ? <q-args> : input('grep> '))
nnoremap <silent> <C-p>      :Gf<CR>
nnoremap <silent> <leader>pf :Ff<CR>
" Space-based, so it works in any terminal (Ctrl-p can be eaten by VS Code)
nnoremap <silent> <leader>ff :Gf<CR>
nnoremap <silent> <leader>fa :Ff<CR>
nnoremap <silent> <leader>ps :Gr<CR>

" ===========================================================================
"  4a. PINNED FILES  (harpoon: a short list of files you jump between)
"      Space a pin this file | Ctrl-e edit the list | Space 1-4 jump
"      The list is per project (cwd) and saved in ~/.cache/compliant-vim.
" ===========================================================================
function! s:MarkFile() abort
  return s:CacheDir() . '/marks-' . substitute(getcwd(), '[^A-Za-z0-9]', '_', 'g')[-120:]
endfunction

function! s:MarksLoad() abort
  let l:f = s:MarkFile()
  return filereadable(l:f) ? readfile(l:f)[: s:mark_slots - 1] : []
endfunction

function! s:MarksSave(list) abort
  call writefile(a:list[: s:mark_slots - 1], s:MarkFile())
endfunction

function! s:MarkAdd() abort
  let l:f = expand('%:p')
  if &buftype !=# '' || l:f ==# '' | call s:Err('not a file') | return | endif
  let l:list = s:MarksLoad()
  if index(l:list, l:f) >= 0 | echo 'already pinned' | return | endif
  if len(l:list) >= s:mark_slots | call s:Err('pin list full: edit it with Ctrl-e') | return | endif
  call s:MarksSave(l:list + [l:f])
  echo 'pinned ' . (len(l:list) + 1) . ': ' . fnamemodify(l:f, ':~:.')
endfunction

function! s:MarkGo(n) abort
  let l:list = s:MarksLoad()
  if a:n > len(l:list) | call s:Err('nothing pinned in slot ' . a:n) | return | endif
  execute 'edit ' . fnameescape(l:list[a:n - 1])
endfunction

function! s:MarkMenuSave() abort
  let l:lines = filter(map(getline(1, '$'), 'fnamemodify(v:val, ":p")'), 'v:val !=# "" && v:val !~# "/$"')
  let l:seen = []
  for l:f in l:lines
    if index(l:seen, l:f) < 0 | call add(l:seen, l:f) | endif
  endfor
  call s:MarksSave(l:seen)
endfunction

function! s:MarkMenu() abort
  let l:w = bufwinnr('^cvim-pins$')
  if l:w > 0 | execute l:w . 'wincmd w' | close | return | endif
  let l:cwd = getcwd()
  botright new
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted nowrap
  setlocal nonumber norelativenumber nolist colorcolumn=
  silent file cvim-pins
  call setline(1, map(s:MarksLoad(), 'fnamemodify(v:val, ":~:.")'))
  let &l:statusline = ' pins: edit/reorder/delete lines, Enter opens, q saves+closes'
  execute 'lcd ' . fnameescape(l:cwd)
  nnoremap <silent> <buffer> q :close<CR>
  nnoremap <silent> <buffer> <C-e> :close<CR>
  nnoremap <silent> <buffer> <CR> :call <SID>MarkMenuOpen()<CR>
  autocmd BufWinLeave <buffer> call s:MarkMenuSave()
endfunction

function! s:MarkMenuOpen() abort
  let l:f = fnamemodify(getline('.'), ':p')
  close
  if l:f !=# '' | execute 'edit ' . fnameescape(l:f) | endif
endfunction

nnoremap <silent> <leader>a :call <SID>MarkAdd()<CR>
nnoremap <silent> <C-e> :call <SID>MarkMenu()<CR>
for s:i in range(min([s:mark_slots, len(s:mark_keys)]))
  execute 'nnoremap <silent> ' . s:mark_keys[s:i] . ' :call <SID>MarkGo(' . (s:i + 1) . ')<CR>'
endfor
command! Pin call s:MarkAdd()
command! Pins call s:MarkMenu()

" ===========================================================================
"  4b. UNDO TREE  (undotree: see and jump between undo branches)  Space u
"      Enter = go to that state, q = close. Uses vim's own undotree().
" ===========================================================================
function! s:UtWalk(entries, depth, out, seqs, cur) abort
  for l:e in a:entries
    if has_key(l:e, 'alt') | call s:UtWalk(l:e.alt, a:depth + 1, a:out, a:seqs, a:cur) | endif
    let l:sv = has_key(l:e, 'save') ? '  [saved ' . l:e.save . ']' : ''
    call add(a:out, (l:e.seq == a:cur ? '>' : ' ') . repeat('| ', a:depth) . '* '
      \ . l:e.seq . '  ' . strftime('%H:%M:%S', l:e.time) . l:sv)
    call add(a:seqs, l:e.seq)
  endfor
endfunction

function! s:UtRender() abort
  let l:me = win_getid()
  if !win_gotoid(b:ut_src) | call s:Err('source window is gone') | return | endif
  let l:ut = undotree()
  call win_gotoid(l:me)
  let l:out = [(l:ut.seq_cur == 0 ? '>' : ' ') . '* 0  (original text)']
  let l:seqs = [0]
  call s:UtWalk(l:ut.entries, 0, l:out, l:seqs, l:ut.seq_cur)
  let b:ut_seqs = l:seqs
  setlocal modifiable
  silent %delete _
  call setline(1, l:out)
  setlocal nomodifiable
  let l:at = index(l:seqs, l:ut.seq_cur)
  call cursor(l:at < 0 ? 1 : l:at + 1, 1)
endfunction

function! s:UtGo() abort
  let l:seq = b:ut_seqs[line('.') - 1]
  let l:me = win_getid()
  if !win_gotoid(b:ut_src) | return | endif
  execute 'undo ' . l:seq
  call win_gotoid(l:me)
  call s:UtRender()
endfunction

function! s:UndoTree() abort
  if &buftype !=# '' | call s:Err('open a file first') | return | endif
  if !has('persistent_undo') && !&undofile | echo 'note: history is session-only' | endif
  let l:src = win_getid()
  vertical topleft 38new
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted nowrap winfixwidth
  setlocal nonumber norelativenumber nolist colorcolumn= cursorline
  silent file cvim-undotree
  let &l:statusline = ' undo tree  Enter=go q=close'
  let b:ut_src = l:src
  nnoremap <silent> <buffer> <CR> :call <SID>UtGo()<CR>
  nnoremap <silent> <buffer> q :close<CR>
  call s:UtRender()
endfunction
nnoremap <silent> <leader>u :call <SID>UndoTree()<CR>
command! UndoTree call s:UndoTree()

" ===========================================================================
"  5. SYNTAX HELP  (what's achievable without a parser; no treesitter)
"     Calls like  foo(  get the Function color in code files, and the theme
"     hook above separates keywords, types, macros and literals.
"     :SynInfo shows which highlight group is under the cursor.
" ===========================================================================
" (no `syntax enable` here: vimrc already ran `syntax on`, and calling it again
" after a theme is set makes vim look for a colorscheme file by that name)
filetype plugin indent on

function! s:FuncMatch() abort
  if exists('w:cv_fn') | silent! call matchdelete(w:cv_fn) | unlet w:cv_fn | endif
  if &buftype ==# '' && index(s:src_ft, &filetype) >= 0
    let w:cv_fn = matchadd('CvFunc',
      \ '\<\%(\%(if\|for\|while\|switch\|return\|sizeof\|catch\|elif\|else\|and\|or\|not\|in\)\>\)\@!\h\w*\ze\s*(', 5)
  endif
endfunction

function! s:SynInfo() abort
  let l:st = synstack(line('.'), col('.'))
  let l:names = map(copy(l:st), 'synIDattr(v:val, "name")')
  echo (empty(l:names) ? 'none' : join(l:names, ' > '))
    \ . ' => ' . synIDattr(synIDtrans(synID(line('.'), col('.'), 1)), 'name')
endfunction
command! SynInfo call s:SynInfo()

augroup cvim_tools
  autocmd!
  autocmd BufWinEnter,WinEnter,FileType * call s:FuncMatch()
augroup END

" ===========================================================================
"  6. GIT  (fugitive-style: status buffer, diff, blame, log, commit)
"     Space gs status | :Gdiff :Gblame :Glog
"     In the status buffer: s stage, u unstage, = diff, cc commit,
"     dd discard changes (asks first), Enter open, q close
" ===========================================================================
function! s:GitRoot(dir) abort
  let l:r = systemlist('git -C ' . shellescape(a:dir) . ' rev-parse --show-toplevel 2>/dev/null')
  return (v:shell_error || empty(l:r)) ? '' : l:r[0]
endfunction

function! s:G(root, args) abort
  return systemlist('git -C ' . shellescape(a:root) . ' ' . a:args . ' 2>&1')
endfunction

function! s:GsPath() abort
  let l:l = getline('.')
  if line('.') == 1 || strlen(l:l) < 4 | return '' | endif
  let l:p = l:l[3:]
  if l:p =~# ' -> ' | let l:p = split(l:p, ' -> ')[-1] | endif
  return substitute(l:p, '^"\(.*\)"$', '\1', '')
endfunction

function! s:GsRender() abort
  let l:pos = line('.')
  setlocal modifiable
  silent %delete _
  call setline(1, s:G(b:git_root, 'status --short --branch'))
  setlocal nomodifiable
  call cursor(min([l:pos, line('$')]), 1)
endfunction

function! s:GsDo(args) abort
  let l:p = s:GsPath()
  if l:p ==# '' | return | endif
  let l:out = s:G(b:git_root, a:args . ' -- ' . shellescape(l:p))
  if v:shell_error | call s:Err(join(l:out, ' ')) | endif
  call s:GsRender()
endfunction

function! s:GsDiff() abort
  let l:p = s:GsPath()
  if l:p ==# '' | return | endif
  let l:staged = getline('.')[0] !~# '[ ?]'
  let l:out = s:G(b:git_root, 'diff ' . (l:staged ? '--cached ' : '') . '-- ' . shellescape(l:p))
  call s:Scratch('cvim-diff', empty(l:out) ? ['(no diff)'] : l:out, 'diff')
endfunction

function! s:GsDiscard() abort
  let l:p = s:GsPath()
  if l:p ==# '' | return | endif
  if getline('.')[1] !~# '[MD]' | echo 'only unstaged changes to tracked files can be discarded' | return | endif
  if confirm('Discard unstaged changes to ' . l:p . '?', "&Yes\n&No", 2) == 1
    call s:GsDo('checkout')
  endif
endfunction

function! s:GsOpen() abort
  let l:p = s:GsPath()
  if l:p ==# '' | return | endif
  let l:f = b:git_root . '/' . l:p
  close
  execute 'edit ' . fnameescape(l:f)
endfunction

function! s:GitCommit(root) abort
  botright 10new
  setlocal buftype=acwrite bufhidden=wipe noswapfile nobuflisted
  silent file cvim-commit
  call setline(1, ['', '# Type the message above. :w commits, :q! aborts. Lines starting # are dropped.'])
  let b:git_root = a:root
  autocmd BufWriteCmd <buffer> call s:DoCommit()
  call cursor(1, 1) | startinsert
endfunction

function! s:DoCommit() abort
  let l:msg = join(filter(getline(1, '$'), 'v:val !~# "^#"'), "\n")
  if substitute(l:msg, '\s', '', 'g') ==# '' | call s:Err('empty commit message') | return | endif
  let l:out = system('git -C ' . shellescape(b:git_root) . ' commit -F - 2>&1', l:msg . "\n")
  if v:shell_error | call s:Err(substitute(l:out, '\n', ' ', 'g')) | return | endif
  setlocal nomodified
  close
  echo split(l:out, "\n")[0]
  if bufwinnr('cvim-gitstatus') > 0
    execute bufwinnr('cvim-gitstatus') . 'wincmd w'
    call s:GsRender()
  endif
endfunction

function! s:GitStatus() abort
  let l:root = s:GitRoot(s:Dir())
  if l:root ==# '' | call s:Err('not a git repository') | return | endif
  let l:w = bufwinnr('cvim-gitstatus')
  if l:w > 0
    execute l:w . 'wincmd w'
  else
    botright 14new
    setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted nowrap
    setlocal nonumber norelativenumber nolist colorcolumn= cursorline
    silent file cvim-gitstatus
    let &l:statusline = ' git  s stage  u unstage  = diff  cc commit  dd discard  q close'
    nnoremap <silent> <buffer> s  :call <SID>GsDo('add')<CR>
    nnoremap <silent> <buffer> u  :call <SID>GsDo('reset -q HEAD')<CR>
    nnoremap <silent> <buffer> =  :call <SID>GsDiff()<CR>
    nnoremap <silent> <buffer> dd :call <SID>GsDiscard()<CR>
    nnoremap <silent> <buffer> cc :call <SID>GitCommit(b:git_root)<CR>
    nnoremap <silent> <buffer> <CR> :call <SID>GsOpen()<CR>
    nnoremap <silent> <buffer> q  :close<CR>
  endif
  let b:git_root = l:root
  call s:GsRender()
endfunction

" file shown side by side with the staged (else committed) version
function! s:Gdiff() abort
  let l:dir = expand('%:p:h') | let l:name = expand('%:t')
  if &buftype !=# '' || s:GitRoot(l:dir) ==# '' | call s:Err('not a tracked file in a git repo') | return | endif
  let l:old = s:G(l:dir, 'show ' . shellescape(':./' . l:name))
  if v:shell_error | let l:old = s:G(l:dir, 'show ' . shellescape('HEAD:./' . l:name)) | endif
  if v:shell_error | call s:Err('no committed version of ' . l:name) | return | endif
  let l:ft = &filetype
  diffthis
  leftabove vnew
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted
  call setline(1, l:old)
  let &l:filetype = l:ft
  setlocal nomodifiable
  silent file cvim-committed
  diffthis
  nnoremap <silent> <buffer> q :diffoff!<Bar>close<CR>
endfunction

function! s:Gblame() abort
  let l:dir = expand('%:p:h') | let l:name = expand('%:t')
  if &buftype !=# '' || s:GitRoot(l:dir) ==# '' | call s:Err('not a tracked file in a git repo') | return | endif
  let l:out = s:G(l:dir, 'blame --date=short -- ' . shellescape(l:name))
  if v:shell_error | call s:Err(join(l:out, ' ')) | return | endif
  let l:top = line('w0') | let l:cur = line('.')
  setlocal scrollbind cursorbind
  leftabove vnew
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted nowrap nonumber norelativenumber nolist colorcolumn=
  call setline(1, map(l:out, 'substitute(v:val, ")\\s.*$", ")", "")'))
  setlocal nomodifiable scrollbind cursorbind
  execute 'vertical resize ' . (max(map(copy(l:out), 'strlen(v:val)')) + 1)
  silent file cvim-blame
  nnoremap <silent> <buffer> q :windo setlocal noscrollbind nocursorbind<Bar>close<CR>
  execute l:top | normal! zt
  execute l:cur
  syncbind
endfunction

function! s:Glog() abort
  let l:dir = expand('%:p:h') | let l:name = expand('%:t')
  if s:GitRoot(l:dir) ==# '' | call s:Err('not a git repository') | return | endif
  let l:out = s:G(l:dir, 'log --oneline --decorate -n 200' . (&buftype ==# '' && l:name !=# '' ? ' -- ' . shellescape(l:name) : ''))
  call s:Scratch('cvim-gitlog', empty(l:out) ? ['(no commits)'] : l:out, '')
endfunction

nnoremap <silent> <leader>gs :call <SID>GitStatus()<CR>
command! Gstatus call s:GitStatus()
command! Gdiff   call s:Gdiff()
command! Gblame  call s:Gblame()
command! Glog    call s:Glog()

" ===========================================================================
"  7. CODE NAVIGATION WITHOUT A LANGUAGE SERVER
"     gd definition (tags, else vim's own search) | gr references -> quickfix
"     Space vrn project-wide rename (asks first) | :Tags builds a tags file
"     Ctrl-t returns from a jump | Ctrl-n/Ctrl-p/Ctrl-y complete in insert
"     Ctrl-Space completes (omni if the filetype has it)
" ===========================================================================
set completeopt=menu,menuone,noselect
set complete=.,w,b,u,t,i

function! s:GoDef() abort
  let l:w = expand('<cword>')
  if l:w ==# '' | return | endif
  try
    execute 'tjump ' . l:w
  catch /^Vim\%((\a\+)\)\=:E\%(426\|433\|257\)/
    try
      normal! gd
    catch
      call s:Err('no definition found for ' . l:w)
    endtry
  endtry
endfunction

function! s:Refs() abort
  let l:w = expand('<cword>')
  if l:w ==# '' | return | endif
  let l:cmd = 'grep -rnIw'
  for l:s in s:find_skip
    let l:cmd .= ' --exclude-dir=' . shellescape(l:s)
  endfor
  let l:out = systemlist(l:cmd . ' -e ' . shellescape(l:w) . ' . 2>/dev/null | head -n 5000')
  if empty(l:out) | echo 'no references' | return | endif
  cgetexpr l:out
  copen
endfunction

function! s:Rename() abort
  let l:w = expand('<cword>')
  if l:w !~# '^\w\+$' | echo 'cursor is not on a plain identifier' | return | endif
  let l:to = input('rename ' . l:w . ' to: ')
  if l:to ==# '' || l:to !~# '^\w\+$' | echo ' cancelled (new name must be one word)' | return | endif
  call s:Refs()
  if getqflist() == [] | return | endif
  if confirm(len(getqflist()) . ' places in ' . len(uniq(sort(map(getqflist(), 'bufnr(v:val.bufnr)')))) . ' files. Rename?', "&Yes\n&No", 2) != 1
    return
  endif
  execute 'cfdo %s/\<' . l:w . '\>/' . l:to . '/ge | update'
endfunction

" universal-ctags / exuberant-ctags needed for -R (macOS's BSD ctags lacks it)
function! s:Tags() abort
  if !executable('ctags') | call s:Err('ctags not installed') | return | endif
  if system('ctags --version 2>&1') !~# 'Universal\|Exuberant'
    call s:Err('this ctags cannot recurse (BSD ctags). Install universal-ctags, or use gr/gd fallbacks.')
    return
  endif
  let l:f = s:CacheDir() . '/tags-' . substitute(getcwd(), '[^A-Za-z0-9]', '_', 'g')[-120:]
  call system('ctags -R -f ' . shellescape(l:f) . ' ' . join(map(copy(s:find_skip), '"--exclude=" . shellescape(v:val)'), ' ') . ' . 2>&1')
  if v:shell_error | call s:Err('ctags failed') | return | endif
  let &tags = './tags,tags,' . substitute(l:f, '[ ,]', '\\&', 'g')
  echo 'tags written: ' . fnamemodify(l:f, ':~')
endfunction

nnoremap <silent> gd :call <SID>GoDef()<CR>
nnoremap <silent> gr :call <SID>Refs()<CR>
nnoremap <silent> <leader>vrn :call <SID>Rename()<CR>
inoremap <expr> <C-Space> (&omnifunc ==# '' ? "\<C-n>" : "\<C-x>\<C-o>")
inoremap <expr> <Nul>     (&omnifunc ==# '' ? "\<C-n>" : "\<C-x>\<C-o>")
command! Tags call s:Tags()

" ===========================================================================
"  :btt  back to terminal, in the netrw directory
"    Vim cannot change its parent shell's directory, so this writes the path
"    to ~/.cache/compliant-vim/cwd and suspends vim (like Ctrl-z). The shell
"    hook in bashrc.sh (or the zsh line in README) cds there at the next
"    prompt. Type  btv  to come back to the same vim session.
" ===========================================================================
function! s:BackToTerm() abort
  let l:d = exists('b:netrw_curdir') ? b:netrw_curdir : s:Dir()
  if !isdirectory(l:d) | return s:Err('btt: not a directory: ' . l:d) | endif
  call writefile([fnamemodify(l:d, ':p')], s:CacheDir() . '/cwd')
  echo 'btt: ' . fnamemodify(l:d, ':~') . '  (btv to return)'
  suspend
endfunction
command! BTT call s:BackToTerm()
cnoreabbrev <expr> btt (getcmdtype() ==# ':' && getcmdline() ==# 'btt') ? 'BTT' : 'btt'

" ===========================================================================
"  :Keys  cheat sheet (leader = Space)
" ===========================================================================
function! s:Keys() abort
  call s:Scratch('cvim-keys', [
    \ 'SETTINGS   4-space indent, nowrap, relative numbers, persistent undo, scrolloff 8',
    \ '',
    \ 'FILES      Space pv       file explorer (netrw)',
    \ '           :btt           suspend vim, shell cds to netrw dir (btv returns)',
    \ '           Space ff       fuzzy: git files (Ctrl-p too)   Space fa  fuzzy: all files (Space pf too)',
    \ '                          in netrw these search the directory netrw is showing',
    \ '           Space ps       grep prompt -> quickfix (Ctrl-k/Ctrl-j next/prev, Space k/j for loclist)',
    \ '           :Ff :Gf :Gr    same, as commands',
    \ '           in picker      type, Ctrl-n/p or Up/Down, Enter open, Esc cancel',
    \ '',
    \ 'PINS        Space a        pin this file           Ctrl-e   edit pin list',
    \ '           Space 1..4     jump to pinned file     :Pin :Pins',
    \ '',
    \ 'UNDO        Space u        undo tree (Enter go to state, q close)',
    \ '',
    \ 'GIT         Space gs       status: s stage, u unstage, = diff, cc commit, dd discard, Enter open',
    \ '           :Gdiff :Gblame :Glog',
    \ '',
    \ 'CODE        gd definition  gr references   Space vrn rename everywhere (asks first)',
    \ '           :Tags build tags (universal-ctags)   Ctrl-t jump back',
    \ '           insert: Ctrl-n/p choose, Ctrl-y accept, Ctrl-Space complete',
    \ '           :SynInfo       highlight group under cursor',
    \ '           language server: starts by itself when installed (install.sh --no-lsp skips it); :LspKeys (menu as you type, Tab accepts)',
    \ '',
    \ 'EDITING     J/K (visual)   move selected lines     J  join, cursor stays',
    \ '           Ctrl-/         toggle comment (line, visual selection, or insert)',
    \ '           Tab/S-Tab      (visual) indent / dedent selection, stops at column 0',
    \ '           Ctrl-d/u, n/N  keep cursor centered     Space p (visual) paste, keep register',
    \ '           y, Space y/Y   copy to the desktop clipboard (OSC 52, works over ssh+tmux)',
    \ '           Space cb       copy as code block + path:lines  Space cp path:line  Space ca file',
    \ '           :Copy {cmd}    copy any Ex output (:Copy clist) Space n  clean view for selecting',
    \ '           Space d        delete to black hole',
    \ '           Space s        replace word in file     Space x  chmod +x this file',
    \ '           / ? :s         matches stay lit; Space h clears them',
    \ '           Ctrl-c         = Esc in insert          Q        disabled',
    \ '           Space R        re-source this file',
    \ ], '')
endfunction
command! Keys call s:Keys()
