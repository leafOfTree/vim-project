function! project#git_worktree#Show()
  let [code, lines] = project#CheckedCommand(['git', 'worktree', 'list', '--porcelain'])
  if code
    return
  endif
  let root = get(project#CommandOutput(['git', 'rev-parse', '--show-toplevel'], 0), 0, '')
  let worktrees = []
  for line in lines
    if line =~# '^worktree '
      let path = strpart(line, 9)
      let item = {'path': path, 'label': '', 'bare': 0, 'current': resolve(path) ==# resolve(root)}
      call add(worktrees, item)
    elseif line =~# '^branch refs/heads/'
      let item.label = strpart(line, 18)
    elseif line ==# 'detached' || line ==# 'bare'
      let item.label = line
      let item.bare = line ==# 'bare'
    endif
  endfor
  " Git lists the main worktree first, including from a linked checkout.
  if empty(worktrees)
    return
  endif
  let s:main_worktree = worktrees[0].path
  let columns = project#list#Tabulate(worktrees, ['label'])
  let s:items = []
  for idx in range(len(worktrees))
    let item = worktrees[idx]
    let item.row = (item.current ? '* ' : '  ').columns[idx].label.'  '.project#DisplayPath(item.path)
    if item.current
      call add(s:items, item)
    else
      call insert(s:items, item)
    endif
  endfor
  call add(s:items, {'separator': 1, 'row': '  '.repeat('-', 46)})
  call add(s:items, {'row': '+ New Worktree'})
  call project#list#Open({
        \'type': 'GIT_WORKTREE', 'prompt': 'Open a worktree:',
        \'Init': function('s:Update'), 'Update': function('s:Update'),
        \'Open': function('s:Open'), 'mappings': project#config#Get('list_mappings_git_worktree'),
        \'handlers': {'remove_worktree': function('s:Remove')},
        \})
endfunction

function! s:Update(input)
  let state = project#list#State()
  let state.list = filter(copy(s:items), {_, item -> stridx(tolower(item.row), tolower(a:input)) >= 0 || stridx(tolower(get(item, 'path', '')), tolower(a:input)) >= 0})
  call project#list#Show(map(copy(state.list), {_, item -> item.row}), a:input)
  call project#list#HighlightCurrentLine(len(state.list))
  call project#list#HighlightInputChars(a:input)
  call project#list#HighlightNoResults()
  call matchadd('Keyword', '^\* \S\+')
endfunction

function! s:Open(item, cmd, input)
  if has_key(a:item, 'separator')
    return
  endif
  if has_key(a:item, 'path')
    if !a:item.current && !a:item.bare
      call project#OpenWorktree(a:item.path)
    endif
    return
  endif
  let name = input('Worktree and branch name: ')
  if empty(name)
    return
  endif
  if name =~# '[/\\]' || name ==# '.' || name ==# '..'
    call project#Warn('Enter a worktree name without a directory path')
    return
  endif
  let path = project#WorktreeDirectory(s:main_worktree).'/'.name
  let [code, _] = project#CheckedCommand(['git', 'worktree', 'add', '--', path])
  if code
    return
  endif
  if project#OpenWorktree(path)
    call project#Warn('Created worktree ['.name.']. Open it later with :ProjectGitWorktree')
  else
    call project#Info('Switched to new worktree ['.name.'] at '.project#DisplayPath(path))
  endif
endfunction

function! s:Remove(state)
  let item = project#list#GetTarget()
  if !has_key(item, 'path') || item.current || item.bare
    return ''
  endif
  if confirm('Remove worktree '.project#DisplayPath(item.path).'?', "&Yes\n&No", 2) == 1
    let [code, out, errors] = project#RunCommand(['git', 'worktree', 'remove', '--', item.path])
    if code
      call project#list#SetInfoOnClose(join(errors + out, ' '))
    endif
    return 'close'
  endif
  return ''
endfunction
