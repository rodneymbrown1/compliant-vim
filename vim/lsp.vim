"##############################################################################
"  COMPLIANT-VIM  |  vim/lsp.vim  |  OPTIONAL THIRD FILE  |  OFFLINE  |  VIM 8.0+
"
"  WHAT THIS FILE IS
"    A Language Server Protocol client written from scratch in plain Vimscript.
"    Paste it BELOW vimrc (and tools.vim if you use it) in ~/.vimrc, or let
"    ./install.sh do it (install.sh --no-lsp leaves it out). vimrc and tools.vim work without it.
"    Type :LspKeys for the cheat sheet.
"
"    The design follows what yegappan/lsp and prabirshrestha/vim-lsp do (one
"    server process per project root, full-document sync, signs for
"    diagnostics, :Lsp* commands, per-buffer maps that only exist while a
"    server is attached). No code from either is included.
"
"  WHAT THIS FILE DOES (security reviewers: grep to confirm)
"    - Starts ONE long-running process per project: the language server you
"      already installed (clangd, pyright-langserver, gopls ...). It starts when you
"      open a file that server supports (or :LspStart); set cvim_lsp_autostart = 0
"      to start only when you type :LspStart. The command is a list,
"      run with no shell:  grep -nE 'job_start|ch_sendraw' vim/lsp.vim
"    - Sends that server the text of the files you have open, over its stdin.
"      That is the whole point of a language server. Check what the server
"      itself does (some download things) before you trust it.
"    - Applies the edits the server sends back for rename, code actions and
"      format. Other files are changed in their buffers only, never written.
"    - Writes ~/.cache/compliant-vim/lsp.log (0600) ONLY while :LspDebug is on.
"      It contains your source text. Delete it when you are done.
"    - Changes key mappings, but only inside a buffer that has a server
"      attached (gd gr K, Tab and Enter in insert mode ...); they are removed
"      when it detaches. Tab is a plain Tab whenever no completion menu is open.
"      While you are in insert mode there it also sets completeopt and pumheight,
"      and puts them back when you leave.
"
"  WHAT THIS FILE DOES NOT DO
"    - NO network from Vim, NO plugins, NO :python/:lua/:ruby, NO sudo, NO
"      package manager, NO downloads. Server text is never run as a command.
"      The only eval() turns %XX in a file:// URI into a byte, after a regex has
"      admitted exactly two hex digits; file paths from a server reach :edit only
"      through fnameescape().
"    - Nothing runs on startup except settings, commands and autocmd
"      definitions, and a PATH lookup for the autostart (cvim_lsp_autostart = 0 turns it off).
"    - No server is installed for you. A server that is not in $PATH is skipped.
"
"  Needs Vim 8.0 with +job +channel +timers. Optional extras when Vim has them:
"  popup windows for hover (8.1+), underlined diagnostics (+textprop, 8.1+).
"  Tested on Vim 9.1 only; written to the 8.0.1763 feature set (RHEL 8).
"
"  Everything here is prefixed Lsp so it can be pasted into the same file as
"  vimrc and tools.vim without name clashes.
"##############################################################################

" ---- knobs (g:cvim_lsp_* set earlier in ~/.vimrc win over these) -------------
let s:lsp_autostart    = get(g:, 'cvim_lsp_autostart', 1)    " 1 = start a server when a matching file opens (0: only :LspStart)
let s:lsp_maps         = get(g:, 'cvim_lsp_maps', 1)         " 0 = define no keys, use the :Lsp* commands
let s:lsp_debounce     = get(g:, 'cvim_lsp_debounce', 150)   " ms after the last edit before the server hears of it
let s:lsp_diag_signs   = get(g:, 'cvim_lsp_diag_signs', 1)   " E> W> I> H> in the sign column
let s:lsp_diag_under   = get(g:, 'cvim_lsp_diag_under', 1)   " underline the range (Vim with +textprop only)
let s:lsp_diag_echo    = get(g:, 'cvim_lsp_diag_echo', 1)    " show the cursor line's message in the command line
let s:lsp_autocomplete = get(g:, 'cvim_lsp_autocomplete', 1) " 1 = completion menu opens as you type
let s:lsp_tab          = get(g:, 'cvim_lsp_tab', 1)          " 1 = Tab accepts the highlighted entry (plain Tab when no menu)
let s:lsp_enter_accepts = get(g:, 'cvim_lsp_enter_accepts', 0) " 1 = Enter accepts the highlighted entry too
let s:lsp_cmp_min      = get(g:, 'cvim_lsp_complete_min', 1) " letters typed before the menu opens
let s:lsp_cmp_delay    = get(g:, 'cvim_lsp_complete_delay', 20) " ms of quiet before asking the server
let s:lsp_cmp_max      = get(g:, 'cvim_lsp_complete_max', 200) " entries kept in the menu
let s:lsp_ctrl_jk      = get(g:, 'cvim_lsp_ctrl_jk', 1)      " 1 = Ctrl-j / Ctrl-k move down / up the open menu
let s:lsp_pumheight    = get(g:, 'cvim_lsp_pumheight', 12)   " rows in the menu
let s:lsp_cmp_docs     = get(g:, 'cvim_lsp_complete_docs', 0) " 1 = documentation beside the menu (Vim 8.1.1882+)
let s:lsp_signature    = get(g:, 'cvim_lsp_signature', 1)    " show the signature after ( and ,

" First installed server that lists the filetype wins, so put yours first via
"   let g:cvim_lsp_servers = [{'name': 'ccls', 'cmd': ['ccls'], 'ft': ['c', 'cpp'], 'root': ['.ccls', '.git']}]
" Keys: name  cmd (list)  ft (list)  root (marker files/dirs, nearest wins)
"       init (initializationOptions)  settings (workspace/configuration answers)
let s:lsp_servers = get(g:, 'cvim_lsp_servers', []) + [
  \ {'name': 'clangd', 'cmd': ['clangd', '--background-index'], 'ft': ['c', 'cpp', 'objc', 'objcpp', 'cuda'],
  \  'root': ['compile_commands.json', 'compile_flags.txt', '.clangd', '.git']},
  \ {'name': 'pyright', 'cmd': ['pyright-langserver', '--stdio'], 'ft': ['python'],
  \  'root': ['pyrightconfig.json', 'pyproject.toml', 'setup.py', 'setup.cfg', 'requirements.txt', '.git']},
  \ {'name': 'pylsp', 'cmd': ['pylsp'], 'ft': ['python'],
  \  'root': ['pyproject.toml', 'setup.py', 'setup.cfg', 'requirements.txt', '.git']},
  \ {'name': 'gopls', 'cmd': ['gopls'], 'ft': ['go', 'gomod'], 'root': ['go.work', 'go.mod', '.git']},
  \ {'name': 'rust-analyzer', 'cmd': ['rust-analyzer'], 'ft': ['rust'], 'root': ['Cargo.toml', '.git']},
  \ {'name': 'tsserver', 'cmd': ['typescript-language-server', '--stdio'],
  \  'ft': ['javascript', 'javascriptreact', 'typescript', 'typescriptreact'],
  \  'root': ['tsconfig.json', 'jsconfig.json', 'package.json', '.git']},
  \ {'name': 'bashls', 'cmd': ['bash-language-server', 'start'], 'ft': ['sh', 'bash'], 'root': ['.git']},
  \ {'name': 'lua-ls', 'cmd': ['lua-language-server'], 'ft': ['lua'], 'root': ['.luarc.json', '.git']},
  \ ]
" -----------------------------------------------------------------------------

" a running Vim keeps its servers across :source ~/.vimrc
if !exists('s:lsp')
  let s:lsp = {'servers': {}, 'on': {}, 'debug': 0, 'sign': 7000, 'timer': 0, 'echoed': 0, 'failed': [], 'sigpop': 0, 'showmode': 0}
endif

" LSP method -> the server capability that says it is implemented
let s:lsp_cap = {
  \ 'textDocument/definition': 'definitionProvider',
  \ 'textDocument/declaration': 'declarationProvider',
  \ 'textDocument/typeDefinition': 'typeDefinitionProvider',
  \ 'textDocument/implementation': 'implementationProvider',
  \ 'textDocument/references': 'referencesProvider',
  \ 'textDocument/hover': 'hoverProvider',
  \ 'textDocument/rename': 'renameProvider',
  \ 'textDocument/codeAction': 'codeActionProvider',
  \ 'textDocument/formatting': 'documentFormattingProvider',
  \ 'textDocument/rangeFormatting': 'documentRangeFormattingProvider',
  \ 'textDocument/documentSymbol': 'documentSymbolProvider',
  \ 'workspace/symbol': 'workspaceSymbolProvider',
  \ 'textDocument/signatureHelp': 'signatureHelpProvider',
  \ 'textDocument/completion': 'completionProvider',
  \ }

" Vim filetype -> LSP languageId, where they differ
let s:lsp_lang = {'sh': 'shellscript', 'bash': 'shellscript', 'objc': 'objective-c', 'objcpp': 'objective-cpp',
  \ 'cs': 'csharp', 'make': 'makefile', 'tex': 'latex', 'dosbatch': 'bat'}

let s:lsp_sev   = {1: 'E', 2: 'W', 3: 'I', 4: 'H'}
let s:lsp_kinds = ['', 'Text', 'Method', 'Function', 'Constructor', 'Field', 'Variable', 'Class', 'Interface',
  \ 'Module', 'Property', 'Unit', 'Value', 'Enum', 'Keyword', 'Snippet', 'Color', 'File', 'Reference', 'Folder',
  \ 'EnumMember', 'Constant', 'Struct', 'Event', 'Operator', 'TypeParameter']
" LSP CompletionItemKind -> the one letter Vim shows in the menu
let s:lsp_kchar = ['', 'o', 'f', 'f', 'f', 'm', 'v', 't', 't', 'M', 'm', 'o', 'v', 't', 'k', 's', 'o', 'M', 'o',
  \ 'M', 'm', 'v', 't', 'o', 'o', 't']

" ===========================================================================
"  small helpers
" ===========================================================================
function! s:LspWarn(msg) abort
  echohl WarningMsg | echom 'lsp: ' . a:msg | echohl None
endfunction

function! s:LspSupported() abort
  return has('job') && has('channel') && has('timers') && exists('*json_encode') && exists('*ch_sendraw')
endfunction

function! s:LspCacheDir() abort
  let l:d = expand('~/.cache/compliant-vim')
  if !isdirectory(l:d) | silent! call mkdir(l:d, 'p', 0700) | endif
  return l:d
endfunction

function! s:LspLog(dir, text) abort
  if !s:lsp.debug | return | endif
  let l:f = s:LspCacheDir() . '/lsp.log'
  let l:new = !filereadable(l:f)
  silent! call writefile([strftime('%H:%M:%S') . ' ' . a:dir . ' ' . a:text[: 4000]], l:f, 'a')
  if l:new | silent! call setfperm(l:f, 'rw-------') | endif
endfunction

" file:// URIs. Bytes outside [A-Za-z0-9._~/-] are %XX escaped.
function! s:LspPct(c) abort
  return join(map(range(len(a:c)), 'printf("%%%02X", char2nr(a:c[v:val]))'), '')
endfunction

function! s:LspUri(path) abort
  return 'file://' . substitute(fnamemodify(a:path, ':p'), '[^A-Za-z0-9._~/-]', '\=s:LspPct(submatch(0))', 'g')
endfunction

function! s:LspPath(uri) abort
  if a:uri !~# '^file://' | return '' | endif
  " the regex only lets two hex digits through, so this eval cannot run anything else
  return substitute(a:uri[7:], '%\(\x\x\)', '\=eval("\"\\x" . submatch(1) . "\"")', 'g')
endfunction

" LSP counts columns in UTF-16 code units, Vim in bytes
function! s:LspU16(line, bytes) abort
  let l:s = strpart(a:line, 0, a:bytes)
  if l:s !~# '[^\x01-\x7f]' | return len(l:s) | endif
  let l:n = 0
  for l:c in str2list(l:s)
    let l:n += l:c > 0xffff ? 2 : 1
  endfor
  return l:n
endfunction

function! s:LspBytes(line, u16) abort
  if a:line !~# '[^\x01-\x7f]' | return min([a:u16, len(a:line)]) | endif
  let l:n = 0
  let l:b = 0
  for l:c in str2list(a:line)
    if l:n >= a:u16 | break | endif
    let l:n += l:c > 0xffff ? 2 : 1
    let l:b += len(nr2char(l:c))
  endfor
  return l:b
endfunction

function! s:LspBufPath(buf) abort
  let l:i = getbufinfo(a:buf)
  return empty(l:i) ? '' : fnamemodify(l:i[0].name, ':p')
endfunction

function! s:LspBufByPath(path) abort
  for l:b in range(1, bufnr('$'))
    if bufexists(l:b) && s:LspBufPath(l:b) ==# a:path | return l:b | endif
  endfor
  return -1
endfunction

" line {lnum} (1-based) of a file: from its buffer if loaded, else from disk
function! s:LspFileLine(path, lnum, cache) abort
  let l:b = s:LspBufByPath(a:path)
  if l:b > 0 && bufloaded(l:b)
    return get(getbufline(l:b, a:lnum), 0, '')
  endif
  if !has_key(a:cache, a:path)
    let a:cache[a:path] = filereadable(a:path) ? readfile(a:path, '', 20000) : []
  endif
  return get(a:cache[a:path], a:lnum - 1, '')
endfunction

function! s:LspPos() abort
  return {'line': line('.') - 1, 'character': s:LspU16(getline('.'), col('.') - 1)}
endfunction

function! s:LspDocPos() abort
  return {'textDocument': {'uri': s:LspUri(expand('%:p'))}, 'position': s:LspPos()}
endfunction

function! s:LspText(buf) abort
  return join(getbufline(a:buf, 1, '$'), "\n") . "\n"
endfunction

" ===========================================================================
"  colors, signs, text properties
" ===========================================================================
function! s:LspHl() abort
  highlight default link LspSignE ErrorMsg
  highlight default link LspSignW WarningMsg
  highlight default link LspSignI Question
  highlight default link LspSignH Comment
  highlight default LspUlE term=underline cterm=underline gui=underline
  highlight default LspUlW term=underline cterm=underline gui=underline
  highlight default LspUlI term=underline cterm=underline gui=underline
  highlight default LspUlH term=underline cterm=underline gui=underline
  highlight default link LspSigParam Title
  if has('signs')
    for [l:k, l:t] in [['E', 'E>'], ['W', 'W>'], ['I', 'I>'], ['H', 'H>']]
      silent! execute 'sign define Lsp' . l:k . ' text=' . l:t . ' texthl=LspSign' . l:k
    endfor
  endif
  if exists('*prop_type_add')
    for l:k in ['E', 'W', 'I', 'H']
      silent! call prop_type_add('LspUl' . l:k, {'highlight': 'LspUl' . l:k, 'priority': 5})
    endfor
    silent! call prop_type_add('LspSigP', {'highlight': 'LspSigParam'})
  endif
endfunction

" vimrc calls this after every :Theme change, with the palette and its highlighter
function! CvLspTheme(p, H) abort
  call a:H('LspSignE', a:p.err,  '', 'bold')
  call a:H('LspSignW', a:p.warn, '', 'bold')
  call a:H('LspSignI', a:p.ok,   '', 'bold')
  call a:H('LspSignH', a:p.dim,  '', '')
  call a:H('LspUlE', a:p.err,  '', 'underline')
  call a:H('LspUlW', a:p.warn, '', 'underline')
  call a:H('LspUlI', '',       '', 'underline')
  call a:H('LspUlH', '',       '', 'underline')
  call a:H('LspSigParam', a:p.acc, '', 'bold,underline')
endfunction
call s:LspHl()

" ===========================================================================
"  servers: choose, spawn, talk, stop
" ===========================================================================
function! s:LspPick(ft, name) abort
  for l:d in s:lsp_servers
    if (a:name ==# '' || l:d.name ==# a:name) && index(l:d.ft, a:ft) >= 0 && executable(l:d.cmd[0])
      return l:d
    endif
  endfor
  return {}
endfunction

" nearest parent of the file that holds one of the server's root markers
function! s:LspRoot(def, file) abort
  let l:start = fnamemodify(a:file, ':p:h')
  let l:cur = l:start
  while 1
    for l:m in get(a:def, 'root', ['.git'])
      if filereadable(l:cur . '/' . l:m) || isdirectory(l:cur . '/' . l:m) | return l:cur | endif
    endfor
    let l:up = fnamemodify(l:cur, ':h')
    if l:up ==# l:cur | break | endif
    let l:cur = l:up
  endwhile
  return l:start
endfunction

function! s:LspSrvOf(buf) abort
  return get(s:lsp.servers, getbufvar(a:buf, 'lsp_srv', ''), {})
endfunction

function! s:LspClientCaps() abort
  return {
    \ 'general': {'positionEncodings': ['utf-16']},
    \ 'workspace': {'applyEdit': v:true, 'configuration': v:true, 'workspaceFolders': v:true,
    \   'workspaceEdit': {'documentChanges': v:true}},
    \ 'textDocument': {
    \   'synchronization': {'didSave': v:true},
    \   'completion': {'completionItem': {'snippetSupport': v:false, 'documentationFormat': ['plaintext']}},
    \   'hover': {'contentFormat': ['plaintext', 'markdown']},
    \   'signatureHelp': {'signatureInformation': {'documentationFormat': ['plaintext'],
    \     'parameterInformation': {'labelOffsetSupport': v:true}}},
    \   'definition': {'linkSupport': v:true},
    \   'declaration': {'linkSupport': v:true},
    \   'typeDefinition': {'linkSupport': v:true},
    \   'implementation': {'linkSupport': v:true},
    \   'documentSymbol': {'hierarchicalDocumentSymbolSupport': v:true},
    \   'codeAction': {'codeActionLiteralSupport': {'codeActionKind': {'valueSet': ['', 'quickfix', 'refactor',
    \     'refactor.extract', 'refactor.inline', 'refactor.rewrite', 'source', 'source.organizeImports']}},
    \     'resolveSupport': {'properties': ['edit']}},
    \   'publishDiagnostics': {},
    \ }}
endfunction

function! s:LspSpawn(key, def, root) abort
  let l:srv = {'key': a:key, 'def': a:def, 'root': a:root, 'state': 'starting', 'bufs': {}, 'rx': '',
    \ 'busy': 0, 'id': 0, 'wait': {}, 'caps': {}, 'diags': {}, 'err': []}
  let l:opt = {'mode': 'raw', 'noblock': 1, 'err_mode': 'nl', 'cwd': a:root,
    \ 'out_cb': function('s:LspOnOut', [a:key]),
    \ 'err_cb': function('s:LspOnErr', [a:key]),
    \ 'exit_cb': function('s:LspOnExit', [a:key])}
  let s:lsp.servers[a:key] = l:srv
  call s:LspLog('==', 'start ' . join(a:def.cmd) . ' in ' . a:root)
  let l:srv.job = job_start(a:def.cmd, l:opt)
  if job_status(l:srv.job) ==# 'fail'
    call remove(s:lsp.servers, a:key)
    call s:LspWarn('could not start ' . a:def.cmd[0])
    return {}
  endif
  let l:srv.ch = job_getchannel(l:srv.job)
  let l:p = {'processId': exists('*getpid') ? getpid() : v:null, 'clientInfo': {'name': 'compliant-vim'},
    \ 'rootUri': s:LspUri(a:root), 'rootPath': a:root,
    \ 'workspaceFolders': [{'uri': s:LspUri(a:root), 'name': fnamemodify(a:root, ':t')}],
    \ 'capabilities': s:LspClientCaps()}
  if has_key(a:def, 'init') | let l:p.initializationOptions = a:def.init | endif
  call s:LspRequest(l:srv, 'initialize', l:p, function('s:LspOnInit'))
  return l:srv
endfunction

function! s:LspSend(srv, msg) abort
  if a:srv.state ==# 'dead' | return | endif
  let l:body = json_encode(extend({'jsonrpc': '2.0'}, a:msg))
  call s:LspLog('->', l:body)
  try
    call ch_sendraw(a:srv.ch, 'Content-Length: ' . len(l:body) . "\r\n\r\n" . l:body)
  catch
    call s:LspLog('!!', 'send failed: ' . v:exception)
  endtry
endfunction

function! s:LspNotify(srv, method, params) abort
  let l:m = {'method': a:method}
  if a:params isnot v:null | let l:m.params = a:params | endif
  call s:LspSend(a:srv, l:m)
endfunction

" Fn is called as Fn(srv, result, error); error is v:null on success
function! s:LspRequest(srv, method, params, Fn) abort
  let a:srv.id += 1
  let a:srv.wait[a:srv.id] = {'fn': a:Fn, 'method': a:method}
  let l:m = {'id': a:srv.id, 'method': a:method}
  if a:params isnot v:null | let l:m.params = a:params | endif
  call s:LspSend(a:srv, l:m)
  return a:srv.id
endfunction

function! s:LspReply(srv, id, result, error) abort
  let l:m = {'id': a:id}
  if a:error isnot v:null | let l:m.error = a:error | else | let l:m.result = a:result | endif
  call s:LspSend(a:srv, l:m)
endfunction

" bytes from the server: frames are  Content-Length: N CRLF CRLF <N bytes of JSON>
function! s:LspOnOut(key, ch, data) abort
  let l:srv = get(s:lsp.servers, a:key, {})
  if empty(l:srv) | return | endif
  let l:srv.rx .= a:data
  if l:srv.busy | return | endif    " a callback below pumped the event loop; the outer loop will see the data
  let l:srv.busy = 1
  try
    while 1
      let l:h = stridx(l:srv.rx, "\r\n\r\n")
      if l:h < 0 | break | endif
      let l:n = matchstr(strpart(l:srv.rx, 0, l:h), '\c\<Content-Length:\s*\zs\d\+')
      if l:n ==# ''
        let l:srv.rx = strpart(l:srv.rx, l:h + 4)    " not a frame: drop it and resync
        continue
      endif
      if len(l:srv.rx) < l:h + 4 + l:n | break | endif
      let l:body = strpart(l:srv.rx, l:h + 4, l:n + 0)
      let l:srv.rx = strpart(l:srv.rx, l:h + 4 + l:n)
      call s:LspLog('<-', l:body)
      try
        let l:msg = json_decode(l:body)
      catch
        continue
      endtry
      try
        call s:LspDispatch(l:srv, l:msg)
      catch
        call s:LspLog('!!', v:exception . ' @ ' . v:throwpoint)
        call s:LspWarn('internal error: ' . v:exception)
      endtry
    endwhile
  finally
    let l:srv.busy = 0
  endtry
endfunction

function! s:LspOnErr(key, ch, line) abort
  let l:srv = get(s:lsp.servers, a:key, {})
  if empty(l:srv) | return | endif
  call add(l:srv.err, a:line)
  if len(l:srv.err) > 30 | call remove(l:srv.err, 0) | endif
  call s:LspLog('E ', a:line)
endfunction

function! s:LspOnExit(key, job, status) abort
  let l:srv = get(s:lsp.servers, a:key, {})
  if empty(l:srv) | return | endif
  let l:was = l:srv.state
  let l:srv.state = 'dead'
  call s:LspForget(l:srv)
  call remove(s:lsp.servers, a:key)
  call s:LspLog('==', 'exit ' . a:status)
  if l:was !=# 'stopping'
    call add(s:lsp.failed, a:key . ' exited with ' . a:status . (empty(l:srv.err) ? '' : ': ' . l:srv.err[-1]))
    call s:LspWarn(l:srv.def.name . ' exited with status ' . a:status . '. :LspStatus shows its last words.')
  endif
endfunction

function! s:LspDispatch(srv, msg) abort
  if type(a:msg) != type({}) | return | endif
  if has_key(a:msg, 'method')
    if has_key(a:msg, 'id') | call s:LspOnRequest(a:srv, a:msg) | else | call s:LspOnNotify(a:srv, a:msg) | endif
  elseif has_key(a:msg, 'id')
    let l:w = get(a:srv.wait, a:msg.id, {})
    if empty(l:w) | return | endif
    call remove(a:srv.wait, a:msg.id)
    call call(l:w.fn, [a:srv, get(a:msg, 'result', v:null), get(a:msg, 'error', v:null)])
  endif
endfunction

function! s:LspSettings(srv, item) abort
  let l:v = get(a:srv.def, 'settings', v:null)
  for l:k in split(get(a:item, 'section', ''), '\.')
    if type(l:v) != type({}) | return v:null | endif
    let l:v = get(l:v, l:k, v:null)
  endfor
  return l:v
endfunction

" requests FROM the server. Anything not listed gets MethodNotFound, never run.
function! s:LspOnRequest(srv, msg) abort
  let l:m = a:msg.method
  let l:p = get(a:msg, 'params', {})
  if type(l:p) != type({}) | let l:p = {} | endif
  if l:m ==# 'workspace/configuration'
    call s:LspReply(a:srv, a:msg.id, map(copy(get(l:p, 'items', [])), 's:LspSettings(a:srv, v:val)'), v:null)
  elseif l:m ==# 'workspace/workspaceFolders'
    call s:LspReply(a:srv, a:msg.id, [{'uri': s:LspUri(a:srv.root), 'name': fnamemodify(a:srv.root, ':t')}], v:null)
  elseif l:m ==# 'workspace/applyEdit'
    try
      call s:LspApplyWorkspaceEdit(get(l:p, 'edit', {}))
      call s:LspReply(a:srv, a:msg.id, {'applied': v:true}, v:null)
    catch
      call s:LspReply(a:srv, a:msg.id, {'applied': v:false, 'failureReason': v:exception}, v:null)
    endtry
  elseif l:m ==# 'client/registerCapability'
    " a server that registers a feature late is telling us it now supports it
    for l:r in get(l:p, 'registrations', [])
      if has_key(s:lsp_cap, get(l:r, 'method', '')) | let a:srv.caps[s:lsp_cap[l:r.method]] = v:true | endif
    endfor
    call s:LspReply(a:srv, a:msg.id, v:null, v:null)
  elseif l:m ==# 'client/unregisterCapability' || l:m ==# 'window/workDoneProgress/create' || l:m ==# 'window/showMessageRequest'
    call s:LspReply(a:srv, a:msg.id, v:null, v:null)
  else
    call s:LspReply(a:srv, a:msg.id, v:null, {'code': -32601, 'message': 'not supported by compliant-vim'})
  endif
endfunction

function! s:LspOnNotify(srv, msg) abort
  let l:m = a:msg.method
  let l:p = get(a:msg, 'params', {})
  if type(l:p) != type({}) | return | endif
  if l:m ==# 'textDocument/publishDiagnostics'
    let a:srv.diags[l:p.uri] = l:p.diagnostics
    let l:b = s:LspBufByPath(s:LspPath(l:p.uri))
    if l:b > 0 | call s:LspDraw(l:b) | endif
  elseif l:m ==# 'window/showMessage' && get(l:p, 'type', 3) <= 2
    call s:LspWarn(a:srv.def.name . ': ' . get(l:p, 'message', ''))
  elseif l:m ==# 'window/logMessage'
    call s:LspLog('LG', get(l:p, 'message', ''))
  endif
endfunction

function! s:LspOnInit(srv, res, err) abort
  if a:err isnot v:null || type(a:res) != type({})
    call s:LspWarn(a:srv.def.name . ' refused to initialize: ' . (type(a:err) == type({}) ? get(a:err, 'message', '') : ''))
    call s:LspKill(a:srv)
    return
  endif
  let a:srv.caps = get(a:res, 'capabilities', {})
  let a:srv.state = 'ready'
  call s:LspNotify(a:srv, 'initialized', {})
  if has_key(a:srv.def, 'settings')
    call s:LspNotify(a:srv, 'workspace/didChangeConfiguration', {'settings': a:srv.def.settings})
  endif
  for l:b in keys(a:srv.bufs)
    call s:LspTouch(str2nr(l:b))
  endfor
  echo 'lsp: ' . a:srv.def.name . ' ready  (' . fnamemodify(a:srv.root, ':~') . ')'
endfunction

" a server is stopping or gone: drop everything it showed us
function! s:LspForget(srv) abort
  for l:b in keys(a:srv.bufs)
    let l:n = str2nr(l:b)
    if bufexists(l:n)
      call s:LspClear(l:n)
      call setbufvar(l:n, 'lsp_srv', '')
      call setbufvar(l:n, 'lsp_open', 0)
      if bufnr('%') == l:n | call s:LspMaps(0) | endif
    endif
  endfor
  let a:srv.bufs = {}
  let a:srv.diags = {}
endfunction

function! s:LspKill(srv) abort
  silent! call job_stop(a:srv.job)
  if has_key(s:lsp.servers, a:srv.key)
    let a:srv.state = 'stopping'
    call s:LspForget(a:srv)
  endif
endfunction

function! s:LspShutdown(srv) abort
  if a:srv.state ==# 'ready'
    call s:LspRequest(a:srv, 'shutdown', v:null, function('s:LspAfterShutdown'))
    call timer_start(1500, function('s:LspKillLater', [a:srv.key]))
    let a:srv.state = 'stopping'
    call s:LspForget(a:srv)
  else
    call s:LspKill(a:srv)
  endif
endfunction

function! s:LspAfterShutdown(srv, res, err) abort
  call s:LspNotify(a:srv, 'exit', v:null)
endfunction

function! s:LspKillLater(key, timer) abort
  let l:srv = get(s:lsp.servers, a:key, {})
  if !empty(l:srv) | silent! call job_stop(l:srv.job) | endif
endfunction

" does the server implement this method?
function! s:LspCan(srv, method) abort
  let l:k = get(s:lsp_cap, a:method, '')
  if l:k ==# '' | return 1 | endif
  let l:v = get(a:srv.caps, l:k, v:false)
  return type(l:v) == type({}) || !empty(l:v)
endfunction

" server for the current buffer, flushed and capable; warns and returns {} if not
function! s:LspUse(method) abort
  let l:buf = bufnr('%')
  let l:srv = s:LspSrvOf(l:buf)
  if empty(l:srv)
    call s:LspWarn('no language server for this buffer (:LspStart)')
    return {}
  endif
  if l:srv.state !=# 'ready'
    call s:LspWarn(l:srv.def.name . ' is not ready (' . l:srv.state . ')')
    return {}
  endif
  if a:method !=# '' && !s:LspCan(l:srv, a:method)
    call s:LspWarn(l:srv.def.name . ' does not support ' . a:method)
    return {}
  endif
  call s:LspTouch(l:buf)
  call s:LspFlush(l:buf)
  return l:srv
endfunction

" ===========================================================================
"  documents: open, change, save, close
" ===========================================================================
function! s:LspAttach(buf) abort
  if getbufvar(a:buf, 'lsp_srv', '') !=# '' | return | endif
  if getbufvar(a:buf, '&buftype') !=# '' || bufname(a:buf) ==# '' | return | endif
  let l:ft = getbufvar(a:buf, '&filetype')
  if !has_key(s:lsp.on, l:ft) | return | endif
  let l:def = s:LspPick(l:ft, s:lsp.on[l:ft])
  if empty(l:def) | return | endif
  let l:root = s:LspRoot(l:def, s:LspBufPath(a:buf))
  let l:key = l:def.name . '@' . l:root
  let l:srv = get(s:lsp.servers, l:key, {})
  if empty(l:srv)
    let l:srv = s:LspSpawn(l:key, l:def, l:root)
    if empty(l:srv) | return | endif
  endif
  call setbufvar(a:buf, 'lsp_srv', l:key)
  let l:srv.bufs[a:buf] = 1
  if bufnr('%') == a:buf | call s:LspMaps(1) | endif
  call s:LspTouch(a:buf)
endfunction

" make the server's view of this buffer match: open it, or send pending edits
function! s:LspTouch(buf) abort
  let l:srv = s:LspSrvOf(a:buf)
  if empty(l:srv) || l:srv.state !=# 'ready' || !bufloaded(a:buf) | return | endif
  if !getbufvar(a:buf, 'lsp_open', 0)
    call setbufvar(a:buf, 'lsp_ver', 1)
    call s:LspNotify(l:srv, 'textDocument/didOpen', {'textDocument': {'uri': s:LspUri(s:LspBufPath(a:buf)),
      \ 'languageId': get(l:srv.def, 'lang', get(s:lsp_lang, getbufvar(a:buf, '&filetype'), getbufvar(a:buf, '&filetype'))),
      \ 'version': 1, 'text': s:LspText(a:buf)}})
    call setbufvar(a:buf, 'lsp_open', 1)
    call setbufvar(a:buf, 'lsp_tick', getbufvar(a:buf, 'changedtick'))
    call s:LspDraw(a:buf)
  else
    call s:LspFlush(a:buf)
  endif
endfunction

" 0 none, 1 full, 2 incremental. We always send the whole text, which the
" protocol allows under both 1 and 2.
function! s:LspSyncKind(srv) abort
  let l:ts = get(a:srv.caps, 'textDocumentSync', 1)
  if type(l:ts) == type({}) | return get(l:ts, 'change', 1) | endif
  return type(l:ts) == type(0) ? l:ts : 1
endfunction

function! s:LspFlush(buf) abort
  let l:srv = s:LspSrvOf(a:buf)
  if empty(l:srv) || l:srv.state !=# 'ready' || !getbufvar(a:buf, 'lsp_open', 0) | return | endif
  let l:t = getbufvar(a:buf, 'lsp_timer', 0)
  if l:t | call timer_stop(l:t) | call setbufvar(a:buf, 'lsp_timer', 0) | endif
  let l:tick = getbufvar(a:buf, 'changedtick')
  if l:tick == getbufvar(a:buf, 'lsp_tick', -1) | return | endif
  call setbufvar(a:buf, 'lsp_tick', l:tick)
  if s:LspSyncKind(l:srv) == 0 | return | endif
  let l:v = getbufvar(a:buf, 'lsp_ver', 1) + 1
  call setbufvar(a:buf, 'lsp_ver', l:v)
  call s:LspNotify(l:srv, 'textDocument/didChange', {'textDocument': {'uri': s:LspUri(s:LspBufPath(a:buf)), 'version': l:v},
    \ 'contentChanges': [{'text': s:LspText(a:buf)}]})
endfunction

function! s:LspOnChange() abort
  if !get(b:, 'lsp_open', 0) | return | endif
  let l:t = get(b:, 'lsp_timer', 0)
  if l:t | call timer_stop(l:t) | endif
  let b:lsp_timer = timer_start(s:lsp_debounce, function('s:LspTimer', [bufnr('%')]))
  if mode() =~# '^i' | call s:LspInsertHooks() | endif
endfunction

function! s:LspTimer(buf, timer) abort
  call setbufvar(a:buf, 'lsp_timer', 0)
  call s:LspFlush(a:buf)
endfunction

function! s:LspOnWritePost() abort
  let l:srv = s:LspSrvOf(bufnr('%'))
  if empty(l:srv) || !get(b:, 'lsp_open', 0) | return | endif
  call s:LspFlush(bufnr('%'))
  let l:p = {'textDocument': {'uri': s:LspUri(expand('%:p'))}}
  let l:s = get(l:srv.caps, 'textDocumentSync', {})
  if type(l:s) == type({}) && type(get(l:s, 'save', 0)) == type({}) && get(l:s.save, 'includeText', 0)
    let l:p.text = s:LspText(bufnr('%'))
  endif
  call s:LspNotify(l:srv, 'textDocument/didSave', l:p)
endfunction

" didClose; the buffer stays attached and reopens when it loads again
function! s:LspClose(buf) abort
  let l:srv = s:LspSrvOf(a:buf)
  if empty(l:srv) || !getbufvar(a:buf, 'lsp_open', 0) | return | endif
  if l:srv.state ==# 'ready'
    call s:LspNotify(l:srv, 'textDocument/didClose', {'textDocument': {'uri': s:LspUri(s:LspBufPath(a:buf))}})
  endif
  call setbufvar(a:buf, 'lsp_open', 0)
  call s:LspClear(a:buf)
endfunction

function! s:LspOnWipe(buf) abort
  let l:srv = s:LspSrvOf(a:buf)
  if !empty(l:srv) | silent! call remove(l:srv.bufs, a:buf) | endif
endfunction

function! s:LspOnFileType() abort
  if !empty(s:lsp.on) | call s:LspAttach(bufnr('%')) | endif
endfunction

function! s:LspOnEnter() abort
  let l:buf = bufnr('%')
  if get(b:, 'lsp_srv', '') ==# ''
    if !empty(s:lsp.on) | call s:LspAttach(l:buf) | endif
    if get(b:, 'lsp_mapped', 0) && get(b:, 'lsp_srv', '') ==# '' | call s:LspMaps(0) | endif
  else
    call s:LspTouch(l:buf)
    if !get(b:, 'lsp_mapped', 0) | call s:LspMaps(1) | endif
  endif
endfunction

" ===========================================================================
"  diagnostics: signs, underline, echo, lists, jumping
" ===========================================================================
function! s:LspClear(buf) abort
  if has('signs')
    for l:id in getbufvar(a:buf, 'lsp_signs', [])
      silent! execute 'sign unplace ' . l:id . ' buffer=' . a:buf
    endfor
  endif
  call setbufvar(a:buf, 'lsp_signs', [])
  call setbufvar(a:buf, 'lsp_diag', [])
  if exists('*prop_remove') && bufloaded(a:buf)
    for l:k in ['E', 'W', 'I', 'H']
      silent! call prop_remove({'type': 'LspUl' . l:k, 'bufnr': a:buf, 'all': 1}, 1, getbufinfo(a:buf)[0].linecount)
    endfor
  endif
endfunction

" the server's diagnostics for a buffer as [{lnum, col, end_lnum, end_col, sev, msg, raw}] in Vim's units
function! s:LspNormDiags(srv, buf) abort
  let l:raw = get(a:srv.diags, s:LspUri(s:LspBufPath(a:buf)), [])
  let l:lines = getbufline(a:buf, 1, '$')
  let l:out = []
  for l:d in l:raw
    let l:r = l:d.range
    let l:sl = get(l:lines, l:r.start.line, '')
    let l:el = get(l:lines, l:r['end'].line, '')
    call add(l:out, {'lnum': l:r.start.line + 1, 'col': s:LspBytes(l:sl, l:r.start.character) + 1,
      \ 'end_lnum': l:r['end'].line + 1, 'end_col': s:LspBytes(l:el, l:r['end'].character) + 1,
      \ 'sev': get(l:d, 'severity', 1), 'msg': substitute(get(l:d, 'message', ''), '\s*\n\s*', ' ', 'g'),
      \ 'src': get(l:d, 'source', ''), 'raw': l:d})
  endfor
  return sort(l:out, {a, b -> a.lnum != b.lnum ? a.lnum - b.lnum : a.col - b.col})
endfunction

function! s:LspDraw(buf) abort
  call s:LspClear(a:buf)
  let l:srv = s:LspSrvOf(a:buf)
  if empty(l:srv) || !bufloaded(a:buf) | return | endif
  let l:list = s:LspNormDiags(l:srv, a:buf)
  call setbufvar(a:buf, 'lsp_diag', l:list)
  let l:ids = []
  let l:seen = {}
  for l:d in l:list
    if s:lsp_diag_signs && has('signs')
      " one sign per line, the worst severity wins (the list is not sorted by severity)
      if !has_key(l:seen, l:d.lnum) || l:d.sev < l:seen[l:d.lnum]
        let l:seen[l:d.lnum] = l:d.sev
      endif
    endif
    if s:lsp_diag_under && exists('*prop_add')
      let l:ec = l:d.end_col
      if l:d.end_lnum == l:d.lnum && l:ec <= l:d.col | let l:ec = l:d.col + 1 | endif   " empty range: mark one character
      let l:ec = min([l:ec, len(get(getbufline(a:buf, l:d.end_lnum), 0, '')) + 1])
      try
        call prop_add(l:d.lnum, l:d.col, {'end_lnum': l:d.end_lnum, 'end_col': l:ec,
          \ 'type': 'LspUl' . get(s:lsp_sev, l:d.sev, 'E'), 'bufnr': a:buf})
      catch
      endtry
    endif
  endfor
  for l:ln in keys(l:seen)
    let s:lsp.sign += 1
    silent! execute 'sign place ' . s:lsp.sign . ' line=' . l:ln . ' name=Lsp' . get(s:lsp_sev, l:seen[l:ln], 'E') . ' buffer=' . a:buf
    call add(l:ids, s:lsp.sign)
  endfor
  call setbufvar(a:buf, 'lsp_signs', l:ids)
endfunction

function! s:LspDiagLine(lnum) abort
  return filter(copy(get(b:, 'lsp_diag', [])), 'v:val.lnum <= a:lnum && v:val.end_lnum >= a:lnum')
endfunction

function! s:LspDiagText(d) abort
  return s:lsp_sev[a:d.sev] . ': ' . a:d.msg . (a:d.src ==# '' ? '' : ' [' . a:d.src . ']')
endfunction

function! s:LspCursor() abort
  if !s:lsp_diag_echo || get(b:, 'lsp_srv', '') ==# '' | return | endif
  if line('.') == get(b:, 'lsp_cline', 0) | return | endif
  let b:lsp_cline = line('.')
  if s:lsp.timer | call timer_stop(s:lsp.timer) | endif
  let s:lsp.timer = timer_start(80, function('s:LspEchoDiag'))
endfunction

function! s:LspEchoDiag(timer) abort
  let s:lsp.timer = 0
  if mode() !=# 'n' | return | endif
  let l:d = s:LspDiagLine(line('.'))
  if empty(l:d)
    if s:lsp.echoed | echo '' | let s:lsp.echoed = 0 | endif
    return
  endif
  let l:t = s:LspDiagText(sort(l:d, {a, b -> a.sev - b.sev})[0])
  echo l:t[: &columns - 12]
  let s:lsp.echoed = 1
endfunction

" :LspDiag next | prev | here | list | all
function! s:LspDiag(what) abort
  let l:diags = get(b:, 'lsp_diag', [])
  if a:what ==# 'all'
    let l:items = []
    for l:b in range(1, bufnr('$'))
      for l:d in getbufvar(l:b, 'lsp_diag', [])
        call add(l:items, {'bufnr': l:b, 'lnum': l:d.lnum, 'col': l:d.col, 'type': s:lsp_sev[l:d.sev], 'text': l:d.msg})
      endfor
    endfor
    call setqflist(l:items)
    call setqflist([], 'a', {'title': 'lsp diagnostics'})
    if empty(l:items) | echo 'lsp: no diagnostics' | else | copen | endif
  elseif a:what ==# 'list'
    call setloclist(0, map(copy(l:diags), "{'bufnr': bufnr('%'), 'lnum': v:val.lnum, 'col': v:val.col, 'type': s:lsp_sev[v:val.sev], 'text': v:val.msg}"))
    call setloclist(0, [], 'a', {'title': 'lsp diagnostics'})
    if empty(l:diags) | echo 'lsp: no diagnostics' | else | lopen | endif
  elseif a:what ==# 'here'
    let l:d = s:LspDiagLine(line('.'))
    if empty(l:d) | echo 'lsp: no diagnostic on this line' | return | endif
    call s:LspShow(map(copy(l:d), 's:LspDiagText(v:val)'), '')
  elseif a:what ==# 'next' || a:what ==# 'prev'
    if empty(l:diags) | echo 'lsp: no diagnostics' | return | endif
    let l:cur = [line('.'), col('.')]
    let l:pick = {}
    let l:order = a:what ==# 'next' ? l:diags : reverse(copy(l:diags))
    for l:d in l:order
      let l:cmp = l:d.lnum != l:cur[0] ? l:d.lnum - l:cur[0] : l:d.col - l:cur[1]
      if (a:what ==# 'next' && l:cmp > 0) || (a:what ==# 'prev' && l:cmp < 0)
        let l:pick = l:d | break
      endif
    endfor
    if empty(l:pick) | let l:pick = l:order[0] | endif    " wrap
    call cursor(l:pick.lnum, l:pick.col)
    normal! zvzz
    echo s:LspDiagText(l:pick)[: &columns - 12]
    let s:lsp.echoed = 1
    let b:lsp_cline = line('.')
  else
    call s:LspWarn('LspDiag next | prev | here | list | all')
  endif
endfunction

" ===========================================================================
"  showing text: popup if Vim has it, else a small split
" ===========================================================================
function! s:LspShow(lines, ft) abort
  if empty(a:lines) | return | endif
  if len(a:lines) == 1 && a:ft ==# ''
    echo a:lines[0][: &columns - 12]
    return
  endif
  if exists('*popup_atcursor')
    call popup_atcursor(a:lines, {'moved': 'any', 'padding': [0, 1, 0, 1], 'border': [],
      \ 'maxwidth': min([&columns - 6, 100]), 'maxheight': 20, 'highlight': 'Pmenu'})
    return
  endif
  call s:LspFloatClose(1)
  let l:at = [bufnr('%'), line('.'), col('.')]
  execute 'silent botright ' . min([len(a:lines), 12]) . 'new'
  let w:lsp_float = 1
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted nowrap nonumber norelativenumber nolist colorcolumn= foldcolumn=0
  call setline(1, a:lines)
  if a:ft !=# '' | let &l:filetype = a:ft | endif
  setlocal nomodifiable
  nnoremap <silent> <buffer> q :close<CR>
  wincmd p
  " like a popup, it goes away when the cursor moves
  let s:lsp.float_at = l:at
  augroup cvim_lsp_float
    autocmd!
    autocmd CursorMoved,InsertEnter,BufLeave * call s:LspFloatClose(0)
  augroup END
endfunction

function! s:LspFloatClose(force) abort
  if !a:force && [bufnr('%'), line('.'), col('.')] ==# get(s:lsp, 'float_at', [])
    return
  endif
  augroup cvim_lsp_float
    autocmd!
  augroup END
  for l:w in range(1, winnr('$'))
    if getwinvar(l:w, 'lsp_float', 0) | execute l:w . 'close' | break | endif
  endfor
endfunction

" ===========================================================================
"  go to definition & friends, references
" ===========================================================================
" LocationLink | Location | list of either  ->  quickfix items
function! s:LspLocs(res) abort
  let l:l = type(a:res) == type([]) ? a:res : (type(a:res) == type({}) ? [a:res] : [])
  let l:out = []
  let l:cache = {}
  for l:x in l:l
    let l:path = s:LspPath(get(l:x, 'targetUri', get(l:x, 'uri', '')))
    let l:r = get(l:x, 'targetSelectionRange', get(l:x, 'range', {}))
    if l:path ==# '' || empty(l:r) | continue | endif
    let l:ln = l:r.start.line + 1
    let l:txt = s:LspFileLine(l:path, l:ln, l:cache)
    call add(l:out, {'filename': l:path, 'lnum': l:ln, 'col': s:LspBytes(l:txt, l:r.start.character) + 1,
      \ 'text': substitute(l:txt, '^\s\+', '', '')})
  endfor
  return l:out
endfunction

function! s:LspJump(item, from, word) abort
  normal! m'
  if exists('*settagstack')
    call settagstack(win_getid(), {'items': [{'bufnr': a:from[0], 'from': a:from, 'matchnr': 1,
      \ 'tagname': a:word ==# '' ? 'lsp' : a:word}]}, 't')
  endif
  if fnamemodify(a:item.filename, ':p') !=# expand('%:p')
    execute 'silent hide edit ' . fnameescape(a:item.filename)
  endif
  call cursor(a:item.lnum, a:item.col)
  normal! zvzz
endfunction

function! s:LspOnLocations(kind, word, from, srv, res, err) abort
  if a:err isnot v:null | return s:LspWarn(get(a:err, 'message', 'request failed')) | endif
  let l:items = s:LspLocs(a:res)
  if empty(l:items)
    echo 'lsp: no ' . a:kind . ' found'
  elseif len(l:items) == 1
    call s:LspJump(l:items[0], a:from, a:word)
  else
    call setqflist(l:items)
    call setqflist([], 'a', {'title': 'lsp ' . a:kind . ': ' . a:word})
    copen
  endif
endfunction

function! s:LspGoto(kind) abort
  let l:srv = s:LspUse('textDocument/' . a:kind)
  if empty(l:srv) | return | endif
  call s:LspRequest(l:srv, 'textDocument/' . a:kind, s:LspDocPos(),
    \ function('s:LspOnLocations', [a:kind, expand('<cword>'), [bufnr('%'), line('.'), col('.'), 0]]))
endfunction

function! s:LspOnRefs(word, srv, res, err) abort
  if a:err isnot v:null | return s:LspWarn(get(a:err, 'message', 'request failed')) | endif
  let l:items = s:LspLocs(a:res)
  if empty(l:items) | echo 'lsp: no references' | return | endif
  call setqflist(l:items)
  call setqflist([], 'a', {'title': 'lsp references: ' . a:word})
  copen
endfunction

function! s:LspRefs() abort
  let l:srv = s:LspUse('textDocument/references')
  if empty(l:srv) | return | endif
  let l:p = s:LspDocPos()
  let l:p.context = {'includeDeclaration': v:true}
  call s:LspRequest(l:srv, 'textDocument/references', l:p, function('s:LspOnRefs', [expand('<cword>')]))
endfunction

" ===========================================================================
"  hover and signature help
" ===========================================================================
function! s:LspMarkup(c) abort
  if type(a:c) == type('') | return a:c
  elseif type(a:c) == type([]) | return join(map(copy(a:c), 's:LspMarkup(v:val)'), "\n\n")
  elseif type(a:c) == type({}) | return get(a:c, 'value', '')
  endif
  return ''
endfunction

" markdown -> plain-ish lines: no code fences, no runs of blank lines
function! s:LspPlain(text) abort
  let l:out = []
  for l:x in split(substitute(a:text, '\r', '', 'g'), "\n", 1)
    if l:x =~# '^\s*```' | continue | endif
    if l:x ==# '' && (empty(l:out) || l:out[-1] ==# '') | continue | endif
    call add(l:out, l:x)
  endfor
  while !empty(l:out) && l:out[-1] ==# '' | call remove(l:out, -1) | endwhile
  return l:out
endfunction

function! s:LspOnHover(srv, res, err) abort
  if a:err isnot v:null | return s:LspWarn(get(a:err, 'message', 'request failed')) | endif
  let l:lines = type(a:res) == type({}) ? s:LspPlain(s:LspMarkup(get(a:res, 'contents', ''))) : []
  if empty(l:lines) | echo 'lsp: nothing to show here' | return | endif
  call s:LspShow(l:lines, 'markdown')
endfunction

function! s:LspHover() abort
  let l:srv = s:LspUse('textDocument/hover')
  if empty(l:srv) | return | endif
  call s:LspRequest(l:srv, 'textDocument/hover', s:LspDocPos(), function('s:LspOnHover'))
endfunction

function! s:LspOnSig(srv, res, err) abort
  if a:err isnot v:null || type(a:res) != type({}) || empty(get(a:res, 'signatures', [])) | return | endif
  let l:i = get(a:res, 'activeSignature', 0)
  let l:sigs = a:res.signatures
  let l:sig = l:sigs[type(l:i) == type(0) && l:i < len(l:sigs) ? l:i : 0]
  let l:lab = l:sig.label
  let l:ap = get(l:sig, 'activeParameter', get(a:res, 'activeParameter', 0))
  let l:ps = get(l:sig, 'parameters', [])
  let l:s = -1
  let l:e = -1
  if type(l:ap) == type(0) && l:ap < len(l:ps)
    let l:pl = l:ps[l:ap].label
    if type(l:pl) == type([])
      let l:s = s:LspBytes(l:lab, l:pl[0])
      let l:e = s:LspBytes(l:lab, l:pl[1])
    else
      let l:s = stridx(l:lab, l:pl)
      let l:e = l:s + len(l:pl)
    endif
  endif
  call s:LspSigShow(l:lab, l:s, l:e)
endfunction

function! s:LspSigClose() abort
  if s:lsp.sigpop | silent! call popup_close(s:lsp.sigpop) | let s:lsp.sigpop = 0 | endif
  " the command line shows the signature with showmode off (insert mode would wipe it)
  if s:lsp.showmode | set showmode | let s:lsp.showmode = 0 | endif
endfunction

" label with bytes [s, e) highlighted: in a popup if Vim has them, else the command line
function! s:LspSigShow(lab, s, e) abort
  call s:LspSigClose()
  if exists('*popup_atcursor') && exists('*prop_add')
    let s:lsp.sigpop = popup_atcursor([a:lab], {'moved': [1, 9999], 'padding': [0, 1, 0, 1], 'highlight': 'Pmenu',
      \ 'maxwidth': &columns - 6})
    if a:s >= 0
      silent! call prop_add(1, a:s + 1, {'length': a:e - a:s, 'type': 'LspSigP', 'bufnr': winbufnr(s:lsp.sigpop)})
    endif
    return
  endif
  if mode() =~# '^i' && &showmode | set noshowmode | let s:lsp.showmode = 1 | endif
  if len(a:lab) > &columns - 12 || a:s < 0
    echo a:lab[: &columns - 12]
    return
  endif
  echo strpart(a:lab, 0, a:s)
  echohl LspSigParam | echon strpart(a:lab, a:s, a:e - a:s) | echohl None
  echon strpart(a:lab, a:e)
endfunction

function! s:LspSignature() abort
  let l:srv = s:LspUse('textDocument/signatureHelp')
  if empty(l:srv) | return | endif
  call s:LspRequest(l:srv, 'textDocument/signatureHelp', s:LspDocPos(), function('s:LspOnSig'))
endfunction

" ===========================================================================
"  completion, the way VS Code does it
"    - the menu opens by itself while you type a word, or after a trigger
"      character such as "."; never in a comment, and not inside a string
"      unless a trigger character was typed
"    - the first entry is highlighted and Tab accepts it. Nothing else changes
"      your text: a space, punctuation, Backspace, Ctrl-e or Esc just carry on,
"      and when no menu is open (or the highlighted entry is already what you
"      typed) Tab is a plain Tab, so indenting is never in the way
"    - typing narrows the list here, case-blind and fuzzy ("gsl" finds
"      getStringLength), without asking the server again
"    - Enter is a newline unless you moved onto an entry (cvim_lsp_enter_accepts)
"    - Ctrl-Space opens the menu by hand
"  Vim 8.0 has no async completion: each reply is handed to complete() when it
"  arrives, and the menu is redrawn from that list as you type.
" ===========================================================================
let s:cmp = {'on': 0, 'buf': 0, 'lnum': 0, 'start': 0, 'req': 0, 'raw': [], 'lc': [], 'srt': [], 'dict': {},
  \ 'incomplete': 0, 'key': '', 'base': '', 'shown': [], 'timer': 0, 'saved': {}}
let s:cmp_typed = 0
" with TextChangedP Vim tells us about typing under the menu, so we filter and Vim must not
let s:cmp_ours = exists('##TextChangedP')

function! s:LspSnippet(s) abort
  let l:t = substitute(a:s, '\${\d\+:\([^}]*\)}', '\1', 'g')
  let l:t = substitute(l:t, '\${\d\+}\|\$\d\+', '', 'g')
  return substitute(l:t, '\\\([$}\\]\)', '\1', 'g')
endfunction

function! s:LspStr(v) abort
  return type(a:v) == type('') ? a:v : ''
endfunction

" [start byte of the word at the cursor, what has been typed of it]
function! s:LspCmpBase() abort
  let l:pre = strpart(getline('.'), 0, col('.') - 1)
  let l:ws = match(l:pre, '\k*$')
  return [l:ws, strpart(l:pre, l:ws)]
endfunction

" is the character before the cursor in a comment (or, if strings, in a string)?
function! s:LspCmpQuiet(strings) abort
  if col('.') < 2 | return 0 | endif
  for l:id in synstack(line('.'), col('.') - 1)
    let l:n = synIDattr(synIDtrans(l:id), 'name')
    if l:n ==# 'Comment' || l:n ==# 'SpecialComment' || (a:strings && (l:n ==# 'String' || l:n ==# 'Character'))
      return 1
    endif
  endfor
  return 0
endfunction

" completeopt and pumheight while a menu may be open; put back on InsertLeave
function! s:LspCmpOpts(on) abort
  if a:on
    if empty(s:cmp.saved) | let s:cmp.saved = {'completeopt': &completeopt, 'pumheight': &pumheight} | endif
    set completeopt=menu,menuone,noinsert
    if s:lsp_cmp_docs && has('patch-8.1.1882') | set completeopt+=popup | endif
    let &pumheight = s:lsp_pumheight
  elseif !empty(s:cmp.saved)
    let &completeopt = s:cmp.saved.completeopt
    let &pumheight = s:cmp.saved.pumheight
    let s:cmp.saved = {}
  endif
endfunction

function! s:LspCmpStop() abort
  if s:cmp.timer | call timer_stop(s:cmp.timer) | let s:cmp.timer = 0 | endif
  let s:cmp.on = 0
  let s:cmp.req += 1        " a reply still on its way is dropped
endfunction

function! s:LspCmpHide() abort
  let s:cmp.key = ''
  if pumvisible() | call complete(col('.'), []) | endif
endfunction

function! s:LspCmpEntry(it) abort
  let l:te = get(a:it, 'textEdit', v:null)
  let l:w = s:LspStr(type(l:te) == type({}) ? get(l:te, 'newText', '') : '')
  if l:w ==# '' | let l:w = s:LspStr(get(a:it, 'insertText', '')) | endif
  if l:w ==# '' | let l:w = s:LspStr(get(a:it, 'label', '')) | endif
  if get(a:it, 'insertTextFormat', 1) == 2 | let l:w = s:LspSnippet(l:w) | endif
  let l:k = get(a:it, 'kind', 0)
  let l:d = substitute(s:LspStr(get(a:it, 'detail', '')), '\n.*', '', '')
  return {'word': substitute(l:w, '\n.*', '', ''), 'abbr': s:LspStr(get(a:it, 'label', '')),
    \ 'menu': substitute(l:d, '\%>40v.*', '', ''),
    \ 'info': s:lsp_cmp_docs ? join(s:LspPlain(s:LspMarkup(get(a:it, 'documentation', ''))), "\n") : '',
    \ 'kind': type(l:k) == type(0) && l:k > 0 && l:k < len(s:lsp_kchar) ? s:lsp_kchar[l:k] : '',
    \ 'icase': 1, 'dup': 1, 'empty': 1, 'equal': s:cmp_ours}
endfunction

" draw the menu for what is typed now: rank the server's list against it, best first
function! s:LspCmpRender() abort
  let l:c = s:cmp
  if !l:c.on || mode() !~# '^i' | return | endif
  let [l:ws, l:q] = s:LspCmpBase()
  if bufnr('%') != l:c.buf || line('.') != l:c.lnum || l:ws != l:c.start
    let l:c.on = 0
    return
  endif
  let l:n = strlen(l:q)
  let l:ql = tolower(l:q)
  let l:sub = l:n > 1 ? '\c\V' . join(map(split(l:q, '\zs'), 'escape(v:val, "\\")'), '\.\*') : ''
  let l:keys = []
  let l:i = 0
  for l:lc in l:c.lc
    if l:n == 0
      call add(l:keys, '5' . l:c.srt[l:i] . "\x01" . l:i)
    else
      let l:p = stridx(l:lc, l:ql)
      if l:p == 0           " exact, then prefix with the case you typed, then prefix
        let l:t = l:lc ==# l:ql ? 0 : (strpart(s:LspStr(get(l:c.raw[l:i], 'label', '')), 0, l:n) ==# l:q ? 1 : 2)
      elseif l:p > 0        " somewhere inside
        let l:t = 3
      elseif l:sub !=# '' && l:lc =~ l:sub    " letters in order ("gsl")
        let l:t = 4
      else
        let l:i += 1
        continue
      endif
      call add(l:keys, l:t . l:c.srt[l:i] . "\x01" . l:i)
    endif
    let l:i += 1
  endfor
  if empty(l:keys) | call s:LspCmpHide() | return | endif
  call sort(l:keys)
  let l:keys = l:keys[: s:lsp_cmp_max - 1]
  let l:key = join(l:keys, "\x02")
  if pumvisible() && l:key ==# l:c.key | return | endif     " same menu: leave it (and its highlight) alone
  let l:shown = []
  for l:k in l:keys
    let l:j = +matchstr(l:k, '\d\+$')
    if !has_key(l:c.dict, l:j) | let l:c.dict[l:j] = s:LspCmpEntry(l:c.raw[l:j]) | endif
    call add(l:shown, l:c.dict[l:j])
  endfor
  " the one entry is what is typed already: nothing to offer, leave Tab alone
  if len(l:shown) == 1 && l:shown[0].word ==# l:q | call s:LspCmpHide() | return | endif
  call s:LspCmpOpts(1)
  let l:c.key = l:key
  let l:c.base = l:q
  let l:c.shown = map(copy(l:shown), 'v:val.word')
  call complete(l:ws + 1, l:shown)
endfunction

function! s:LspOnComplete(ctx, srv, res, err) abort
  let l:c = s:cmp
  if a:ctx.req != l:c.req | return | endif
  if a:err isnot v:null
    let l:c.on = 0
    return
  endif
  if mode() !~# '^i' || bufnr('%') != a:ctx.buf || line('.') != a:ctx.lnum | return | endif
  let l:items = type(a:res) == type({}) ? get(a:res, 'items', []) : (type(a:res) == type([]) ? a:res : [])
  if type(l:items) != type([]) | let l:items = [] | endif
  let l:c.raw = l:items
  let l:c.incomplete = type(a:res) == type({}) && get(a:res, 'isIncomplete', 0) ? 1 : 0
  let l:c.lc = map(copy(l:items), 'tolower(s:LspStr(get(v:val, "filterText", get(v:val, "label", ""))))')
  let l:c.srt = map(copy(l:items), 's:LspStr(get(v:val, "sortText", get(v:val, "label", "")))')
  let l:c.dict = {}
  call s:LspCmpRender()
endfunction

" ask the server; kind: 1 typed a word or Ctrl-Space, 2 trigger character, 3 the list was incomplete
function! s:LspCmpAsk(kind, char, warn) abort
  let l:buf = bufnr('%')
  if a:warn
    let l:srv = s:LspUse('textDocument/completion')
  else
    let l:srv = s:LspSrvOf(l:buf)
    if empty(l:srv) || l:srv.state !=# 'ready' || !s:LspCan(l:srv, 'textDocument/completion') | return 0 | endif
    call s:LspTouch(l:buf)
    call s:LspFlush(l:buf)
  endif
  if empty(l:srv) | return 0 | endif
  let l:ws = s:LspCmpBase()[0]
  let l:c = s:cmp
  let l:c.req += 1
  if !(l:c.on && l:c.buf == l:buf && l:c.lnum == line('.') && l:c.start == l:ws)    " a new word: forget the old list
    call extend(l:c, {'on': 1, 'buf': l:buf, 'lnum': line('.'), 'start': l:ws, 'raw': [], 'lc': [], 'srt': [],
      \ 'dict': {}, 'incomplete': 0, 'key': ''})
  endif
  let l:p = s:LspDocPos()
  let l:p.context = {'triggerKind': a:kind}
  if a:kind == 2 | let l:p.context.triggerCharacter = a:char | endif
  call s:LspRequest(l:srv, 'textDocument/completion', l:p, function('s:LspOnComplete',
    \ [{'req': l:c.req, 'buf': l:buf, 'lnum': line('.')}]))
  return 1
endfunction

function! s:LspCmpFire(kind, char, buf, lnum, timer) abort
  let s:cmp.timer = 0
  if mode() !~# '^i' || bufnr('%') != a:buf || line('.') != a:lnum | return | endif
  call s:LspCmpAsk(a:kind, a:char, 0)
endfunction

" a short pause so a burst of typing makes one request
function! s:LspCmpSoon(kind, char) abort
  if s:cmp.timer | call timer_stop(s:cmp.timer) | endif
  let s:cmp.timer = timer_start(s:lsp_cmp_delay, function('s:LspCmpFire', [a:kind, a:char, bufnr('%'), line('.')]))
endfunction

" a key was typed (not pasted, not Tab-accepted): decide what the menu does
function! s:LspCmpTyped(srv) abort
  let l:c = matchstr(strpart(getline('.'), 0, col('.') - 1), '.$')
  if l:c ==# '' | return | endif
  let l:trig = index(s:LspTriggers(a:srv, 'completionProvider'), l:c) >= 0
  if (l:c !~# '\k' && !l:trig) || s:LspCmpQuiet(!l:trig)
    call s:LspCmpStop()
    return
  endif
  if l:trig
    call s:LspCmpSoon(2, l:c)
    return
  endif
  let [l:ws, l:q] = s:LspCmpBase()
  if l:q =~# '^\d'          " numbers are not names
    call s:LspCmpStop()
    return
  endif
  if s:cmp.on && s:cmp.buf == bufnr('%') && s:cmp.lnum == line('.') && s:cmp.start == l:ws
    if s:cmp.incomplete | call s:LspCmpSoon(3, '') | endif
    call s:LspCmpRender()
  elseif strchars(l:q) >= s:lsp_cmp_min
    call s:LspCmpSoon(1, '')
  endif
endfunction

function! s:LspCmpCharPre() abort
  let s:cmp_typed = 1
endfunction

" index of the highlighted entry (-1: none). Vim before 8.1 cannot say: the first one then
function! s:LspCmpSel() abort
  return exists('*complete_info') ? complete_info(['selected']).selected : 0
endfunction

" did the user move onto an entry (Ctrl-n/p put it in the text, arrows only highlight it)?
function! s:LspCmpPicked() abort
  if !s:cmp.on || line('.') != s:cmp.lnum || col('.') - 1 < s:cmp.start | return 1 | endif
  return strpart(getline('.'), s:cmp.start, col('.') - 1 - s:cmp.start) !=# s:cmp.base || s:LspCmpSel() > 0
endfunction

" <expr> maps. Tab: accept the highlighted entry, else a plain Tab
function! s:LspTab() abort
  if !pumvisible() | return "\<Tab>" | endif
  let l:sel = s:LspCmpSel()
  if l:sel < 0 | return "\<C-e>\<Tab>" | endif
  if s:cmp.on && !s:LspCmpPicked() && get(s:cmp.shown, l:sel, '') ==# s:cmp.base
    return "\<C-e>\<Tab>"
  endif
  call s:LspCmpStop()
  return "\<C-y>"
endfunction

" Enter: a newline, unless you moved onto an entry (then it accepts, like Tab)
function! s:LspEnter() abort
  if !pumvisible() || !s:cmp.on | return "\<CR>" | endif
  if s:lsp_enter_accepts || s:LspCmpPicked()
    call s:LspCmpStop()
    return "\<C-y>"
  endif
  return "\<C-e>\<CR>"
endfunction

" Ctrl-j / Ctrl-k: down / up the menu (highlight only, like the arrow keys); with no menu
" open they are the keys Vim gives them (newline, digraph)
function! s:LspMenuMove(key, fallback) abort
  return pumvisible() ? a:key : a:fallback
endfunction

" <expr> map for Ctrl-Space: asks the server, or falls back to Vim's own word completion
function! s:LspComplete() abort
  return s:LspCmpAsk(1, '', 1) ? '' : "\<C-n>"
endfunction

function! s:LspTriggers(srv, cap) abort
  let l:p = get(a:srv.caps, a:cap, {})
  return type(l:p) == type({}) ? get(l:p, 'triggerCharacters', []) : []
endfunction

" TextChangedI/P: the character just typed may call for completion or a signature
function! s:LspInsertHooks() abort
  let l:srv = s:LspSrvOf(bufnr('%'))
  if empty(l:srv) || l:srv.state !=# 'ready' | return | endif
  let l:typed = s:cmp_typed
  let s:cmp_typed = 0
  let l:c = strpart(getline('.'), col('.') - 2, 1)
  if s:lsp_signature && s:LspCan(l:srv, 'textDocument/signatureHelp')
    let l:st = s:LspTriggers(l:srv, 'signatureHelpProvider')
    if index(empty(l:st) ? ['(', ','] : l:st, l:c) >= 0
      call timer_start(s:lsp_debounce + 20, function('s:LspLater', ['sig', bufnr('%'), b:changedtick]))
    endif
  endif
  if l:typed && s:lsp_autocomplete && s:LspCan(l:srv, 'textDocument/completion')
    call s:LspCmpTyped(l:srv)
  endif
endfunction

function! s:LspLater(what, buf, tick, timer) abort
  if mode() !~# '^i' || bufnr('%') != a:buf || b:changedtick != a:tick | return | endif
  call s:LspSignature()
endfunction

" ===========================================================================
"  edits: rename, format, code actions. A TextEdit list is spliced into the
"  lines in memory (last edit first, so earlier positions stay valid) and only
"  the changed middle of the buffer is rewritten.
" ===========================================================================
function! s:LspEditCmp(a, b) abort
  if a:a.sl != a:b.sl | return a:a.sl > a:b.sl ? -1 : 1 | endif
  if a:a.sc != a:b.sc | return a:a.sc > a:b.sc ? -1 : 1 | endif
  return a:a.i > a:b.i ? -1 : (a:a.i < a:b.i ? 1 : 0)
endfunction

function! s:LspApplyEdits(edits) abort
  let l:orig = getline(1, '$')
  let l:ov = l:orig + ['']      " line after the final newline, where an edit at end-of-file lands
  let l:lines = copy(l:ov)
  let l:last = len(l:ov) - 1
  let l:es = []
  let l:i = 0
  for l:e in a:edits
    let l:r = l:e.range
    call add(l:es, {'sl': min([l:r.start.line, l:last]), 'sc': l:r.start.character,
      \ 'el': min([l:r['end'].line, l:last]), 'ec': l:r['end'].character, 'text': l:e.newText, 'i': l:i})
    let l:i += 1
  endfor
  call sort(l:es, function('s:LspEditCmp'))
  for l:e in l:es
    let l:sb = s:LspBytes(l:ov[l:e.sl], l:e.sc)
    let l:eb = s:LspBytes(l:ov[l:e.el], l:e.ec)
    let l:new = split(l:e.text, '\r\?\n', 1)
    let l:new[0] = strpart(l:lines[l:e.sl], 0, l:sb) . l:new[0]
    let l:new[-1] = l:new[-1] . strpart(l:lines[l:e.el], l:eb)
    call remove(l:lines, l:e.sl, l:e.el)
    call extend(l:lines, l:new, l:e.sl)
  endfor
  if len(l:lines) > 0 && l:lines[-1] ==# '' | call remove(l:lines, -1) | endif
  let l:no = len(l:orig)
  let l:nn = len(l:lines)
  let l:a = 0
  while l:a < min([l:no, l:nn]) && l:orig[l:a] ==# l:lines[l:a] | let l:a += 1 | endwhile
  let l:t = 0
  while l:t < min([l:no, l:nn]) - l:a && l:orig[l:no - 1 - l:t] ==# l:lines[l:nn - 1 - l:t] | let l:t += 1 | endwhile
  let l:old = l:no - l:a - l:t
  let l:mid = l:lines[l:a : l:nn - l:t - 1]
  if l:old == 0 && empty(l:mid) | return 0 | endif
  let l:view = winsaveview()
  if l:old > 0
    silent keepjumps execute (l:a + 1) . ',' . (l:a + l:old) . 'delete _'
  endif
  if !empty(l:mid)
    call append(l:a, l:mid)
    if l:old == l:no && l:no > 0 && line('$') > l:nn | silent keepjumps $delete _ | endif    " the empty line a full delete leaves
  endif
  call winrestview(l:view)
  return len(a:edits)
endfunction

" {changes} or {documentChanges}; returns [edits applied, files touched]
function! s:LspApplyWorkspaceEdit(we) abort
  let l:by = {}
  let l:order = []
  let l:dc = get(a:we, 'documentChanges', v:null)
  if type(l:dc) == type([])
    for l:c in l:dc
      if type(l:c) == type({}) && has_key(l:c, 'textDocument') && has_key(l:c, 'edits')
        let l:p = s:LspPath(l:c.textDocument.uri)
        if !has_key(l:by, l:p) | let l:by[l:p] = [] | call add(l:order, l:p) | endif
        call extend(l:by[l:p], l:c.edits)
      else
        call s:LspWarn('file create/rename/delete from the server is not supported; skipped')
      endif
    endfor
  elseif type(get(a:we, 'changes', 0)) == type({})
    for l:u in keys(a:we.changes)
      let l:p = s:LspPath(l:u)
      let l:by[l:p] = a:we.changes[l:u]
      call add(l:order, l:p)
    endfor
  endif
  let l:home = bufnr('%')
  let l:view = winsaveview()
  let l:n = 0
  for l:p in l:order
    if l:p ==# '' || (!filereadable(l:p) && s:LspBufByPath(l:p) < 0) | continue | endif
    if fnamemodify(l:p, ':p') !=# expand('%:p') | execute 'silent hide edit ' . fnameescape(l:p) | endif
    let l:n += s:LspApplyEdits(l:by[l:p])
  endfor
  if bufnr('%') != l:home | execute 'silent! hide buffer ' . l:home | endif
  call winrestview(l:view)
  return [l:n, len(l:order)]
endfunction

function! s:LspOnRename(srv, res, err) abort
  if a:err isnot v:null | return s:LspWarn(get(a:err, 'message', 'rename failed')) | endif
  if type(a:res) != type({}) | echo 'lsp: nothing to rename' | return | endif
  let [l:n, l:f] = s:LspApplyWorkspaceEdit(a:res)
  echo 'lsp: renamed in ' . l:n . ' places, ' . l:f . ' files. Not saved: :wa writes them.'
endfunction

function! s:LspRename(name) abort
  let l:srv = s:LspUse('textDocument/rename')
  if empty(l:srv) | return | endif
  let l:w = expand('<cword>')
  let l:to = a:name !=# '' ? a:name : input('rename ' . l:w . ' to: ', l:w)
  if l:to ==# '' || l:to ==# l:w | echo ' cancelled' | return | endif
  let l:p = s:LspDocPos()
  let l:p.newName = l:to
  call s:LspRequest(l:srv, 'textDocument/rename', l:p, function('s:LspOnRename'))
endfunction

function! s:LspOnFormat(srv, res, err) abort
  if a:err isnot v:null | return s:LspWarn(get(a:err, 'message', 'format failed')) | endif
  if type(a:res) != type([]) || empty(a:res) | echo 'lsp: nothing to format' | return | endif
  call s:LspApplyWorkspaceEdit({'changes': {s:LspUri(expand('%:p')): a:res}})
endfunction

function! s:LspFormat(l1, l2, range) abort
  let l:m = a:range ? 'textDocument/rangeFormatting' : 'textDocument/formatting'
  let l:srv = s:LspUse(l:m)
  if empty(l:srv) | return | endif
  let l:p = {'textDocument': {'uri': s:LspUri(expand('%:p'))},
    \ 'options': {'tabSize': shiftwidth(), 'insertSpaces': &expandtab ? v:true : v:false}}
  if a:range
    let l:p.range = {'start': {'line': a:l1 - 1, 'character': 0},
      \ 'end': {'line': a:l2 - 1, 'character': s:LspU16(getline(a:l2), len(getline(a:l2)))}}
  endif
  call s:LspRequest(l:srv, l:m, l:p, function('s:LspOnFormat'))
endfunction

function! s:LspRunAction(srv, act) abort
  let l:cmd = get(a:act, 'command', v:null)
  if has_key(a:act, 'edit')
    call s:LspApplyWorkspaceEdit(a:act.edit)
  elseif l:cmd is v:null && s:LspCan(a:srv, 'codeAction/resolve')
    call s:LspRequest(a:srv, 'codeAction/resolve', a:act, function('s:LspOnResolved'))
    return
  endif
  if type(l:cmd) == type({})             " CodeAction.command is a Command object
    call s:LspRequest(a:srv, 'workspace/executeCommand', {'command': l:cmd.command,
      \ 'arguments': get(l:cmd, 'arguments', [])}, function('s:LspOnExec'))
  elseif type(l:cmd) == type('')         " the action is itself a Command
    call s:LspRequest(a:srv, 'workspace/executeCommand', {'command': l:cmd,
      \ 'arguments': get(a:act, 'arguments', [])}, function('s:LspOnExec'))
  endif
endfunction

function! s:LspOnResolved(srv, res, err) abort
  if type(a:res) == type({}) && has_key(a:res, 'edit') | call s:LspApplyWorkspaceEdit(a:res.edit) | endif
endfunction

function! s:LspOnExec(srv, res, err) abort
  if a:err isnot v:null | call s:LspWarn(get(a:err, 'message', 'command failed')) | endif
endfunction

" the menu waits for a keypress, so it runs from a timer, not inside the channel callback
function! s:LspPickAction(key, acts, timer) abort
  let l:srv = get(s:lsp.servers, a:key, {})
  if empty(l:srv) | return | endif
  let l:menu = ['code actions:']
  for l:i in range(len(a:acts))
    call add(l:menu, printf('%2d. %s', l:i + 1, a:acts[l:i].title))
  endfor
  let l:n = inputlist(l:menu)
  if l:n >= 1 && l:n <= len(a:acts) | call s:LspRunAction(l:srv, a:acts[l:n - 1]) | endif
endfunction

function! s:LspOnActions(srv, res, err) abort
  if a:err isnot v:null | return s:LspWarn(get(a:err, 'message', 'request failed')) | endif
  let l:acts = type(a:res) == type([]) ? filter(copy(a:res), "type(v:val) == type({}) && !has_key(v:val, 'disabled')") : []
  if empty(l:acts) | echo 'lsp: no code actions here' | return | endif
  call timer_start(0, function('s:LspPickAction', [a:srv.key, l:acts]))
endfunction

function! s:LspCodeAction(l1, l2, range) abort
  let l:srv = s:LspUse('textDocument/codeAction')
  if empty(l:srv) | return | endif
  if a:range
    let l:rng = {'start': {'line': a:l1 - 1, 'character': 0},
      \ 'end': {'line': a:l2 - 1, 'character': s:LspU16(getline(a:l2), len(getline(a:l2)))}}
    let l:diags = filter(copy(get(b:, 'lsp_diag', [])), 'v:val.lnum >= a:l1 && v:val.lnum <= a:l2')
  else
    let l:pos = s:LspPos()
    let l:rng = {'start': l:pos, 'end': l:pos}
    let l:diags = s:LspDiagLine(line('.'))
  endif
  call s:LspRequest(l:srv, 'textDocument/codeAction', {'textDocument': {'uri': s:LspUri(expand('%:p'))}, 'range': l:rng,
    \ 'context': {'diagnostics': map(copy(l:diags), 'v:val.raw')}}, function('s:LspOnActions'))
endfunction

" ===========================================================================
"  symbols: outline of this file, search across the project
" ===========================================================================
function! s:LspFlatten(syms, depth, file, out, lines) abort
  for l:s in a:syms
    let l:r = get(l:s, 'selectionRange', get(get(l:s, 'location', {}), 'range', {}))
    if empty(l:r) | continue | endif
    let l:f = a:file
    if has_key(l:s, 'location') | let l:f = s:LspPath(l:s.location.uri) | endif
    let l:txt = s:LspFileLine(l:f, l:r.start.line + 1, a:lines)
    let l:k = get(l:s, 'kind', 0)
    call add(a:out, {'filename': l:f, 'lnum': l:r.start.line + 1, 'col': s:LspBytes(l:txt, l:r.start.character) + 1,
      \ 'text': repeat('  ', a:depth) . (l:k > 0 && l:k < len(s:lsp_kinds) ? s:lsp_kinds[l:k] : '?') . ' ' . l:s.name})
    if has_key(l:s, 'children') | call s:LspFlatten(l:s.children, a:depth + 1, l:f, a:out, a:lines) | endif
  endfor
endfunction

function! s:LspOnSymbols(file, loc, srv, res, err) abort
  if a:err isnot v:null | return s:LspWarn(get(a:err, 'message', 'request failed')) | endif
  let l:out = []
  if type(a:res) == type([]) | call s:LspFlatten(a:res, 0, a:file, l:out, {}) | endif
  if empty(l:out) | echo 'lsp: no symbols' | return | endif
  if a:loc
    call setloclist(0, l:out)
    call setloclist(0, [], 'a', {'title': 'lsp outline'})
    lopen
  else
    call setqflist(l:out)
    call setqflist([], 'a', {'title': 'lsp symbols'})
    copen
  endif
endfunction

function! s:LspOutline() abort
  let l:srv = s:LspUse('textDocument/documentSymbol')
  if empty(l:srv) | return | endif
  call s:LspRequest(l:srv, 'textDocument/documentSymbol', {'textDocument': {'uri': s:LspUri(expand('%:p'))}},
    \ function('s:LspOnSymbols', [expand('%:p'), 1]))
endfunction

function! s:LspWorkspaceSymbols(q) abort
  let l:srv = s:LspUse('workspace/symbol')
  if empty(l:srv) | return | endif
  let l:q = a:q !=# '' ? a:q : input('symbol: ')
  if l:q ==# '' | return | endif
  call s:LspRequest(l:srv, 'workspace/symbol', {'query': l:q}, function('s:LspOnSymbols', ['', 0]))
endfunction

" ===========================================================================
"  commands: start, stop, status
" ===========================================================================
function! s:LspStart(name) abort
  if !s:LspSupported()
    return s:LspWarn('this Vim lacks +job +channel +timers (needs 8.0 or newer)')
  endif
  let l:ft = &filetype
  if l:ft ==# '' || &buftype !=# '' || expand('%') ==# ''
    return s:LspWarn('open a saved file with a filetype first')
  endif
  let l:def = s:LspPick(l:ft, a:name)
  if empty(l:def)
    let l:want = filter(copy(s:lsp_servers), 'index(v:val.ft, l:ft) >= 0 && (a:name ==# "" || v:val.name ==# a:name)')
    return s:LspWarn(empty(l:want) ? 'no server configured for filetype ' . l:ft . ' (g:cvim_lsp_servers)'
      \ : 'not found in $PATH: ' . join(map(l:want, 'v:val.cmd[0]'), ', '))
  endif
  for l:f in l:def.ft | let s:lsp.on[l:f] = l:def.name | endfor
  for l:b in range(1, bufnr('$'))
    if bufloaded(l:b) | call s:LspAttach(l:b) | endif
  endfor
endfunction

function! s:LspStop(all) abort
  let l:cur = s:LspSrvOf(bufnr('%'))
  let l:list = a:all ? values(s:lsp.servers) : (empty(l:cur) ? [] : [l:cur])
  if empty(l:list) | echo 'lsp: no server for this buffer' | return | endif
  for l:s in l:list
    for l:f in l:s.def.ft | silent! call remove(s:lsp.on, l:f) | endfor
    call s:LspShutdown(l:s)
  endfor
endfunction

function! s:LspRestart() abort
  let l:cur = s:LspSrvOf(bufnr('%'))
  let l:name = empty(l:cur) ? '' : l:cur.def.name
  call s:LspStop(0)
  call timer_start(1800, function('s:LspRestartLater', [l:name, bufnr('%')]))
endfunction

function! s:LspRestartLater(name, buf, timer) abort
  if bufnr('%') != a:buf | return | endif
  call s:LspStart(a:name)
endfunction

function! s:LspStatus() abort
  if empty(s:lsp.servers) | echo 'lsp: no servers running. :LspStart in a source file.' | endif
  for l:s in values(s:lsp.servers)
    echo printf('%-14s %-9s %2d buffers  %s', l:s.def.name, l:s.state, len(l:s.bufs), fnamemodify(l:s.root, ':~'))
    if l:s.state !=# 'ready' && !empty(l:s.err) | echo '    ' . l:s.err[-1] | endif
  endfor
  for l:f in s:lsp.failed | echo 'earlier: ' . l:f | endfor
  echo 'logging: ' . (s:lsp.debug ? 'on  ' . s:LspCacheDir() . '/lsp.log' : 'off  (:LspDebug)')
endfunction

function! s:LspDebug() abort
  let s:lsp.debug = !s:lsp.debug
  echo 'lsp: logging ' . (s:lsp.debug ? 'ON -> ' . s:LspCacheDir() . '/lsp.log (contains your source text)' : 'off')
endfunction

function! s:LspLogOpen() abort
  let l:f = s:LspCacheDir() . '/lsp.log'
  if !filereadable(l:f) | echo 'lsp: no log yet (:LspDebug, then use the server)' | return | endif
  execute 'botright split ' . fnameescape(l:f)
  normal! G
endfunction

function! s:LspLeave() abort
  for l:s in values(s:lsp.servers)
    if l:s.state ==# 'ready'
      call s:LspRequest(l:s, 'shutdown', v:null, function('s:LspAfterShutdown'))
    endif
    silent! call job_stop(l:s.job)
  endfor
endfunction

function! s:LspNameComplete(A, L, P) abort
  return filter(map(copy(s:lsp_servers), 'v:val.name'), 'v:val =~# "^" . a:A')
endfunction

function! s:LspDiagComplete(A, L, P) abort
  return filter(['next', 'prev', 'here', 'list', 'all'], 'v:val =~# "^" . a:A')
endfunction

" ===========================================================================
"  keys: set in a buffer only while a server is attached
" ===========================================================================
let s:lsp_nmaps = [
  \ ['gd', ':LspGotoDefinition<CR>'], ['gD', ':LspGotoDeclaration<CR>'], ['gy', ':LspGotoTypeDef<CR>'],
  \ ['gi', ':LspGotoImpl<CR>'], ['gr', ':LspShowReferences<CR>'], ['K', ':LspHover<CR>'],
  \ ['<leader>vrn', ':LspRename<CR>'], ['<leader>vca', ':LspCodeAction<CR>'], ['<leader>vf', ':LspFormat<CR>'],
  \ ['<leader>vd', ':LspDiag here<CR>'], ['<leader>vo', ':LspOutline<CR>'], ['<leader>vws', ':LspSymbolSearch<CR>'],
  \ ['[d', ':LspDiag prev<CR>'], [']d', ':LspDiag next<CR>']]
let s:lsp_vmaps = [['<leader>vf', ':LspFormat<CR>'], ['<leader>vca', ':LspCodeAction<CR>']]

function! s:LspMaps(on) abort
  if a:on && !s:lsp_maps | return | endif
  for [l:k, l:r] in s:lsp_nmaps
    if a:on | execute 'nnoremap <silent> <buffer> ' . l:k . ' ' . l:r
    else    | silent! execute 'nunmap <buffer> ' . l:k | endif
  endfor
  for [l:k, l:r] in s:lsp_vmaps
    if a:on | execute 'xnoremap <silent> <buffer> ' . l:k . ' ' . l:r
    else    | silent! execute 'xunmap <buffer> ' . l:k | endif
  endfor
  for l:k in ['<C-Space>', '<Nul>']
    if a:on | execute 'inoremap <silent> <buffer> <expr> ' . l:k . ' <SID>LspComplete()'
    else    | silent! execute 'iunmap <buffer> ' . l:k | endif
  endfor
  if s:lsp_tab
    if a:on | execute 'inoremap <silent> <buffer> <expr> <Tab> <SID>LspTab()'
    else    | silent! iunmap <buffer> <Tab> | endif
  endif
  if s:lsp_ctrl_jk
    if a:on
      execute 'inoremap <silent> <buffer> <expr> <C-j> <SID>LspMenuMove("\<Down>", "\<C-j>")'
      execute 'inoremap <silent> <buffer> <expr> <C-k> <SID>LspMenuMove("\<Up>", "\<C-k>")'
    else
      silent! iunmap <buffer> <C-j>
      silent! iunmap <buffer> <C-k>
    endif
  endif
  if a:on | execute 'inoremap <silent> <buffer> <expr> <CR> <SID>LspEnter()'
  else    | silent! iunmap <buffer> <CR> | endif
  let b:lsp_mapped = a:on
endfunction

function! s:LspKeys() abort
  botright new
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted nowrap nonumber norelativenumber nolist colorcolumn=
  silent! file cvim-lsp-keys
  call setline(1, [
    \ 'START      :LspStart [server]   start the server by hand (it starts by itself unless cvim_lsp_autostart = 0)',
    \ '           :LspStop  :LspStopAll  :LspRestart  :LspStatus   :LspDebug (log)  :LspLog',
    \ '',
    \ 'KEYS       (only in buffers with a server; Space is <leader> with tools.vim)',
    \ '           gd definition  gD declaration  gy type  gi implementation  gr references (quickfix)',
    \ '           K hover        Space vrn rename        Space vca code action (visual: range)',
    \ '           Space vf format (visual: range)        Space vo outline   Space vws symbol search',
    \ '           [d ]d previous/next diagnostic         Space vd diagnostics on this line',
    \ '           Ctrl-t jump back after gd/gD/gy/gi     Ctrl-o also works',
    \ '           insert: the menu opens as you type; Tab accepts the highlighted entry (plain Tab',
    \ '                   when no menu is open); Space, Backspace, Ctrl-e or Esc just dismiss it;',
    \ '                   Ctrl-j / Ctrl-k move down / up the menu (also Down/Up, Ctrl-n/p)',
    \ '                   Enter is a newline (after moving onto an entry it accepts); Ctrl-Space opens it',
    \ '',
    \ 'COMMANDS    :LspGotoDefinition :LspGotoDeclaration :LspGotoTypeDef :LspGotoImpl :LspShowReferences',
    \ '           :LspHover :LspShowSignature :LspRename [name] :LspCodeAction :LspFormat',
    \ '           :LspOutline (loclist)  :LspSymbolSearch [query] (quickfix)',
    \ '           :LspDiag next|prev|here|list|all',
    \ ])
  setlocal nomodifiable
  nnoremap <silent> <buffer> q :close<CR>
endfunction

command! -nargs=? -complete=customlist,s:LspNameComplete LspStart call s:LspStart(<q-args>)
command! LspStop     call s:LspStop(0)
command! LspStopAll  call s:LspStop(1)
command! LspRestart  call s:LspRestart()
command! LspStatus   call s:LspStatus()
command! LspDebug    call s:LspDebug()
command! LspLog      call s:LspLogOpen()
command! LspKeys     call s:LspKeys()
command! LspGotoDefinition  call s:LspGoto('definition')
command! LspGotoDeclaration call s:LspGoto('declaration')
command! LspGotoTypeDef     call s:LspGoto('typeDefinition')
command! LspGotoImpl        call s:LspGoto('implementation')
command! LspShowReferences  call s:LspRefs()
command! LspHover           call s:LspHover()
command! LspShowSignature   call s:LspSignature()
command! -nargs=? LspRename call s:LspRename(<q-args>)
command! -range LspCodeAction call s:LspCodeAction(<line1>, <line2>, <range>)
command! -range LspFormat     call s:LspFormat(<line1>, <line2>, <range>)
command! LspOutline         call s:LspOutline()
command! -nargs=? LspSymbolSearch call s:LspWorkspaceSymbols(<q-args>)
command! -nargs=1 -complete=customlist,s:LspDiagComplete LspDiag call s:LspDiag(<q-args>)

augroup cvim_lsp
  autocmd!
  autocmd FileType * call s:LspOnFileType()
  autocmd BufEnter,BufReadPost * call s:LspOnEnter()
  autocmd BufWritePre * call s:LspFlush(bufnr('%'))
  autocmd BufWritePost * call s:LspOnWritePost()
  autocmd TextChanged,TextChangedI * call s:LspOnChange()
  if exists('##TextChangedP')
    autocmd TextChangedP * call s:LspOnChange()
  endif
  autocmd InsertLeave * call s:LspFlush(bufnr('%')) | call s:LspSigClose() | call s:LspCmpStop() | call s:LspCmpOpts(0)
  autocmd InsertCharPre * call s:LspCmpCharPre()
  autocmd BufUnload,BufFilePre * call s:LspClose(+expand('<abuf>'))
  autocmd BufFilePost * call s:LspOnEnter()
  autocmd BufWipeout * call s:LspOnWipe(+expand('<abuf>'))
  autocmd CursorMoved * call s:LspCursor()
  autocmd VimLeavePre * call s:LspLeave()
augroup END

" vimrc applied its theme before this file existed: run it again so CvLspTheme fires
if exists('g:cvim_theme') && exists(':Theme')
  silent! execute 'Theme ' . g:cvim_theme
endif

" opt in to starting servers by themselves: the first installed one per filetype
if s:lsp_autostart && s:LspSupported()
  for s:lsp_d in s:lsp_servers
    if executable(s:lsp_d.cmd[0])
      for s:lsp_f in s:lsp_d.ft
        if !has_key(s:lsp.on, s:lsp_f) | let s:lsp.on[s:lsp_f] = s:lsp_d.name | endif
      endfor
    endif
  endfor
  unlet! s:lsp_d s:lsp_f
endif
