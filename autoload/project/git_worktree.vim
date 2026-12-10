function! project#git_worktree#Show()
  let [code, lines] = project#CheckedCommand(['git', 'worktree', 'list', '--porcelain'])
  if code
    return
  endif
  let root = get(project#CommandOutput(['git', 'rev-parse', '--show-toplevel'], 0), 0, '')
  let worktrees = []
  let commits = {}
  for line in lines
    if line =~# '^worktree '
      let path = strpart(line, 9)
      let item = {'path': path, 'label': '', 'bare': 0, 'current': resolve(path) ==# resolve(root)}
      call add(worktrees, item)
    elseif line =~# '^HEAD [0-9a-f]\+$' && line !~# '^HEAD 0\+$'
      let item.head = strpart(line, 5)
      let commits[item.head] = {}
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
  if !empty(commits)
    let cmd = ['git', 'log', '--no-walk', '--no-notes', '--no-show-signature', '--format=%H%x09%an%x09%cr%x09%ct%x09%s']
    for line in project#CommandOutput(cmd + keys(commits) + ['--'], 0)
      let fields = split(line, "\t", 1)
      if len(fields) >= 5
        let commits[fields[0]] = {'author': fields[1], 'date': project#ShortenDate(fields[2]),
              \'timestamp': str2nr(fields[3]), 'message': join(fields[4:], ' ')}
      endif
    endfor
  endif
  let widths = [0, 0, 10, 0]
  for item in worktrees
    call extend(item, get(commits, get(item, 'head', ''), {}))
    for key in ['message', 'author', 'date']
      let item[key] = get(item, key, '')
    endfor
    let widths[0] = max([widths[0], strdisplaywidth(item.label)])
    let widths[1] = max([widths[1], strdisplaywidth(item.message)])
    let widths[3] = max([widths[3], strdisplaywidth(item.date)])
    let item.search = join([item.label, item.message, item.author, item.date, item.path], ' ')
  endfor
  let widths[0] = min([widths[0], max([10, &columns / 5])])
  let widths[1] = min([widths[1], max([20, &columns / 3])])
  call sort(worktrees, {a, b -> get(a, 'timestamp', -1) - get(b, 'timestamp', -1)})
  let columns = project#list#TabulateFixed(worktrees, ['label', 'message', 'author', 'date'], widths)
  for idx in range(len(worktrees))
    let item = worktrees[idx]
    let col = columns[idx]
    let item.row = (item.current ? '* ' : '  ').join([col.label, col.message, col.author,
          \col.date, project#DisplayPath(item.path)], ' ')
  endfor
  let s:items = worktrees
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
  let state.list = filter(copy(s:items), {_, item -> stridx(tolower(item.row), tolower(a:input)) >= 0 || stridx(tolower(get(item, 'search', '')), tolower(a:input)) >= 0})
  call project#list#Show(map(copy(state.list), {_, item -> item.row}), a:input)
  call project#list#HighlightCurrentLine(len(state.list))
  call project#list#HighlightInputWords(a:input)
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
