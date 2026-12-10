" Tests of the branch list: merging the selected branch (<C-o>)

function! s:Git(repo, args)
  return system('git -C '.shellescape(a:repo).' '.a:args)
endfunction

" A project whose repository has a branch 'feature' with one more commit,
" changing a:feature_file. The current branch stays the first one
function! s:OpenRepo(name, feature_file)
  let base = Helper_TmpDir(a:name)
  let repo = base.'/proj'
  call mkdir(repo, 'p')
  call writefile(['one'], repo.'/tracked.txt')
  call s:Git(repo, 'init -q')
  call s:Git(repo, 'config user.name t')
  call s:Git(repo, 'config user.email t@t')
  call s:Git(repo, 'add .')
  call s:Git(repo, 'commit -q -m init')
  call s:Git(repo, 'checkout -q -b feature')
  call writefile(['feature'], repo.'/'.a:feature_file)
  call s:Git(repo, 'add .')
  call s:Git(repo, 'commit -q -m feature')
  call s:Git(repo, 'checkout -q -')

  let project = {'name': 'proj', 'path': base, 'fullpath': repo, 'note': '', 'option': {}}
  call Helper_Call('autoload/project.vim', 'InitProjectConfig', [project])
  call project#OpenProject(project)
  return repo
endfunction

function! s:CloseRepo(repo)
  call s:Git(a:repo, 'merge --abort')
  call project#QuitProject()
  silent! %bwipeout!
endfunction

function! Test_merge_branch_asks_first()
  let repo = s:OpenRepo('merge branch', 'feature.txt')
  try
    " 'n' keeps the list open without merging, <Esc> closes it
    call feedkeys("feature\<C-o>n\<Esc>", 't')
    ProjectGitBranch
    call assert_false(filereadable(repo.'/feature.txt'))

    " 'y' merges and closes the list
    call feedkeys("feature\<C-o>y", 't')
    ProjectGitBranch
    call assert_equal(['feature'], readfile(repo.'/feature.txt'))
    call assert_equal(-1, bufwinnr('vim_project_list'))
  finally
    call s:CloseRepo(repo)
  endtry
endfunction

function! Test_merge_branch_with_conflict_leaves_it_to_resolve()
  let repo = s:OpenRepo('merge conflict', 'tracked.txt')
  try
    call writefile(['mine'], repo.'/tracked.txt')
    call s:Git(repo, 'commit -q -am mine')

    call feedkeys("feature\<C-o>y", 't')
    silent! ProjectGitBranch
    " The list closes, the conflict is there to resolve in local changes
    call assert_equal(-1, bufwinnr('vim_project_list'))
    call assert_match('UU tracked.txt', s:Git(repo, 'status --porcelain'))
  finally
    call s:CloseRepo(repo)
  endtry
endfunction

function! Test_branch_list_fetches_in_background()
  let repo = s:OpenRepo('branch fetch', 'feature.txt')
  let remote = fnamemodify(repo, ':h').'/remote.git'
  let other = fnamemodify(repo, ':h').'/other'
  try
    call system('git init -q --bare '.shellescape(remote))
    call s:Git(repo, 'remote add origin '.shellescape(remote))
    call s:Git(repo, 'push -q origin HEAD')
    " Someone else pushes a new branch
    call system('git clone -q '.shellescape(remote).' '.shellescape(other))
    call s:Git(other, 'push -q origin HEAD:refs/heads/from-other')
    call assert_notmatch('from-other', s:Git(repo, 'branch -r'))

    call Helper_Call('autoload/project/git_branch.vim', 'StartFetch', [])
    let tries = 0
    while Helper_ScriptVar('autoload/project/git_branch.vim', 'fetch_job') isnot v:null && tries < 200
      sleep 20m
      let tries += 1
    endwhile
    call assert_match('origin/from-other', s:Git(repo, 'branch -r'))
  finally
    call s:CloseRepo(repo)
  endtry
endfunction

function! Test_open_linked_worktree_from_picker()
  let repo = s:OpenRepo('worktree picker', 'feature.txt')
  let storage = $vim_project_config.'/worktrees'
  try
    call system('GIT_COMMITTER_DATE=2001-01-01T00:00:00Z git -C '.shellescape(repo).' commit -q --amend --no-edit')
    call assert_equal(0, v:shell_error)
    let detached = fnamemodify(repo, ':h').'/detached'
    call s:Git(repo, 'worktree add -q --detach '.shellescape(detached).' feature')
    call feedkeys("\<Esc>", 't')
    ProjectGitWorktree
    let items = Helper_ScriptVar('autoload/project/git_worktree.vim', 'items')
    call assert_true(items[0].current)
    call assert_equal('detached', items[1].label)
    for item in filter(copy(items), 'has_key(v:val, "path")')
      let subject = item.label ==# 'detached' ? 'feature' : 'init'
      call assert_match(subject.'\s\+t\s\+\d\+[ys]\s', item.row)
    endfor
    call feedkeys("New Worktree\<CR>demo\<CR>", 't')
    ProjectGitWorktree
    let path = storage.'/demo'
    call assert_equal('demo', trim(s:Git(path, 'branch --show-current')))
    call assert_true(stridx(execute('messages'), 'Switched to new worktree [demo] at '.project#ReplaceHomeWithTide(path)) >= 0)
    call assert_equal(resolve(path), resolve($vim_project))
    call assert_equal(project#ReplaceHomeWithTide(path.'/src'), project#DisplayPath(path.'/src'))
    call assert_equal(project#ReplaceHomeWithTide(storage.'/second'), project#DisplayPath(storage.'/second'))
    call assert_equal('$vim_project_config/init.vim', project#DisplayPath($vim_project_config.'/init.vim'))
    call feedkeys("\<C-u>New Worktree\<CR>second\<CR>", 't')
    ProjectGitWorktree
    call assert_equal('second', trim(s:Git(storage.'/second', 'branch --show-current')))
    call assert_equal(resolve(trim(s:Git(storage.'/second', 'rev-parse --absolute-git-dir')).'/HEAD'),
          \ resolve(Helper_Call('autoload/project.vim', 'HeadFile', [])))
  finally
    call s:CloseRepo(repo)
  endtry
endfunction
