# Windows PowerShell 5.1 or PowerShell 7. Run .\ega -help for examples.
[CmdletBinding()]
param(
    [Parameter(Position=0)]
    [ValidateSet('build','rebuild','test','package','check-env','status','commit','push','commit-push','help',
        'branches','new-branch','switch','previous','rename-branch','delete-branch','remotes','fetch','pull','add','unstage','diff','staged','log','show','blame','reflog','stash','stash-list','stash-show','stash-apply','stash-pop','merge','merge-continue','merge-abort','rebase','rebase-continue','rebase-abort','cherry-pick','cherry-pick-continue','cherry-pick-abort','revert','revert-continue','revert-abort','tags','tag','push-tag')]
    [string]$Action = 'build',
    [Parameter(Position=1)]
    [Alias('Message')][string]$Value,
    [string]$Preset = 'Debug',
    [ValidateNotNullOrEmpty()][string]$File,
    [switch]$All,
    [switch]$Help
)

$ErrorActionPreference = 'Stop'
$firmwareName = 'RM27_PowerControl_V0.1'

function Invoke-ProjectTool {
    param([string]$Tool, [string[]]$Arguments)
    & $Tool @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Tool failed (exit $LASTEXITCODE). Stopping."
    }
}

function Build-Firmware {
    $buildArgs = @('--build','--preset',$Preset,'--parallel')
    if ($Action -eq 'rebuild') { $buildArgs += '--clean-first' }
    Invoke-ProjectTool cmake @('--preset',$Preset)
    Invoke-ProjectTool cmake $buildArgs
    Write-Host "Firmware: $PSScriptRoot\build\$Preset"
}

function Test-Firmware {
    Invoke-ProjectTool python @('USER/Tests/verify_locked.py',"build/$Preset/$firmwareName.elf")
    Invoke-ProjectTool 'g++' @('-std=c++14','-O2','-IUSER/Inc','USER/Tests/DataTest.cpp','-o','build/DataTest.exe')
    Invoke-ProjectTool '.\build\DataTest.exe' @()
    Write-Host 'PASS: host data tests'
}

function Test-ProjectEnvironment {
    $missing = @()
    foreach ($tool in 'cmake','ninja','arm-none-eabi-gcc','arm-none-eabi-g++','arm-none-eabi-objcopy',
             'arm-none-eabi-nm','python','g++','git') {
        $exe = Get-Command $tool -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (!$exe) { $missing += $tool; continue }
        $version = & $exe.Source --version | Select-Object -First 1
        Write-Host "$tool  $version  [$($exe.Source)]"
    }
    if ($missing) { throw "Missing tools: $($missing -join ', ')" }
    Invoke-ProjectTool cmake @('--list-presets')
    Invoke-ProjectTool git @('-c','core.quotePath=false','status','--short','--branch')
    $null = Invoke-ProjectTool git @('remote','get-url','--push','origin')
    Write-Host 'origin configured. No network connection or login attempted.'
}

function Export-FirmwarePackage {
    $revision = Invoke-ProjectTool git @('rev-parse','--short','HEAD')
    if (Invoke-ProjectTool git @('status','--porcelain')) { $revision += '-dirty' }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $folder = "build/packages/$firmwareName-$Preset-$revision-$stamp"
    $null = New-Item -ItemType Directory -Path $folder
    $hashes = foreach ($ext in 'elf','hex','bin','map') {
        $file = "$firmwareName.$ext"
        Copy-Item -LiteralPath "build/$Preset/$file" -Destination $folder
        $digest = (Get-FileHash -Algorithm SHA256 -LiteralPath "$folder/$file").Hash
        "$digest  $file"
    }
    $hashes | Set-Content -LiteralPath "$folder/SHA256SUMS.txt" -Encoding ASCII
    Compress-Archive -Path "$folder/*" -DestinationPath "$folder.zip"
    Write-Host "Package: $folder.zip"
}

function Save-ProjectCommit {
    if ($File) {
        # --only excludes unrelated index entries, even when already staged.
        if (Test-Path -LiteralPath $File -PathType Leaf) {
            Invoke-ProjectTool git @('--literal-pathspecs','add','--',$File)
        } else {
            # A missing path may be a deleted file, but never accept a directory.
            $kind = git cat-file -t "HEAD:$File" 2>$null
            if ($LASTEXITCODE -ne 0 -or $kind -ne 'blob') { throw "Expected one file: $File" }
        }
        Invoke-ProjectTool git @('--literal-pathspecs','commit','--only','-m',$Value,'--',$File)
        return
    }
    if ($All) { Invoke-ProjectTool git @('add','-A','--','.') }
    git diff --cached --quiet --exit-code
    if ($LASTEXITCODE -eq 0) {
        throw 'Nothing staged. Stage files first or specify -All. Use push for existing commits.'
    }
    if ($LASTEXITCODE -ne 1) { throw 'Cannot inspect the Git index.' }
    Invoke-ProjectTool git @('--no-pager','-c','core.quotePath=false','diff','--cached','--stat')
    Invoke-ProjectTool git @('commit','-m',$Value)
}

function Push-ProjectBranch {
    Invoke-ProjectTool git @('push','--set-upstream','origin','HEAD')
}

# Git arguments are fixed tokens. User input is always a separate argument.
$gitCommands = [ordered]@{
    'branches' = @('branch -avv', 'none', '', '列出本地分支和已知远端分支，星号标记当前分支。')
    'new-branch' = @('switch --create', 'required', 'feature/can', '从当前提交新建并切换本地分支。首次推送用 .\ega push。')
    'switch' = @('switch --', 'required', 'main', '切换已有分支。远端新分支可先 fetch 再用短名称切换。')
    'previous' = @('switch -', 'none', '', '切回上一个分支。')
    'rename-branch' = @('branch -m', 'required', '新名称', '将当前本地分支改名，不改远端。')
    'delete-branch' = @('branch -d --', 'required', '分支名', '按 Git 的合并检查删除本地分支，不强制删除。')
    'remotes' = @('remote -v', 'none', '', '列出远端地址。')
    'fetch' = @('fetch origin --tags', 'none', '', '获取 origin 最新分支和标签，不合并到工作区。')
    'pull' = @('pull --ff-only --no-rebase', 'none', '', '从当前分支的上游快进更新。历史分叉时停止，不自动合并或变基。')
    'add' = @('add --', 'path', '文件或目录 | -All', '暂存指定路径，或用 -All 暂存整个项目。')
    'unstage' = @('reset --', 'path', '文件或目录 | -All', '取消暂存，保留磁盘文件和工作区修改。')
    'diff' = @('diff --', 'optionalPath', '[路径]', '查看未暂存差异。')
    'staged' = @('diff --cached --', 'optionalPath', '[路径]', '查看已暂存差异。')
    'log' = @('log --oneline --decorate --graph -30 --', 'optionalPath', '[路径]', '查看最近 30 条提交及分支图。')
    'show' = @('show', 'optional', '[提交号]', '查看一次提交的内容，默认 HEAD。')
    'blame' = @('blame --', 'pathOnly', '文件', '逐行查看文件的最近修改者和提交。')
    'reflog' = @('reflog -30', 'none', '', '查看最近 30 次 HEAD 变动。')
    'stash' = @('stash push', 'stash', '[说明] [-All]', '临时保存已跟踪的改动。-All 也收起未跟踪的新文件，不包含忽略项。')
    'stash-list' = @('stash list', 'none', '', '列出临时保存记录。')
    'stash-show' = @('stash show -p -u', 'index', '[编号]', '查看临时保存的差异，默认最新记录。')
    'stash-apply' = @('stash apply', 'index', '[编号]', '恢复临时改动并保留记录，默认最新记录。')
    'stash-pop' = @('stash pop', 'index', '[编号]', '恢复临时改动，成功后移除该记录，默认最新记录。')
    'merge' = @('merge --no-edit', 'required', '分支名', '将指定分支合并到当前分支，使用默认合并说明。')
    'merge-continue' = @('merge --continue', 'none', '', '解决冲突并暂存后完成合并。')
    'merge-abort' = @('merge --abort', 'none', '', '中止当前合并。')
    'rebase' = @('rebase', 'required', '基线分支', '将当前分支变基到指定分支，会改写本地提交历史。')
    'rebase-continue' = @('rebase --continue', 'none', '', '解决冲突并暂存后继续变基。')
    'rebase-abort' = @('rebase --abort', 'none', '', '中止当前变基。')
    'cherry-pick' = @('cherry-pick', 'commitId', '提交号', '将指定提交应用到当前分支。')
    'cherry-pick-continue' = @('cherry-pick --continue', 'none', '', '解决冲突并暂存后继续应用提交。')
    'cherry-pick-abort' = @('cherry-pick --abort', 'none', '', '中止当前 cherry-pick。')
    'revert' = @('revert --no-edit', 'commitId', '提交号', '创建一条反向提交，保留已有历史。')
    'revert-continue' = @('revert --continue', 'none', '', '解决冲突并暂存后继续反向提交。')
    'revert-abort' = @('revert --abort', 'none', '', '中止当前反向提交。')
    'tags' = @('tag --list --sort=-version:refname', 'none', '', '按版本号列出本地标签。')
    'tag' = @('tag --', 'required', 'v0.1.0', '为当前提交创建本地轻量标签。')
    'push-tag' = @('push origin tag', 'required', 'v0.1.0', '只推送指定标签到 origin。')
}

function Invoke-GitAction {
    $spec = $gitCommands[$Action]
    $mode = $spec[1]
    $gitArgs = @('--no-pager','-c','core.quotePath=false')
    $hasValue = ![string]::IsNullOrWhiteSpace($Value)
    $pathMode = $mode -in 'path','pathOnly','optionalPath'
    if ($pathMode) { $gitArgs += '--literal-pathspecs' }
    $gitArgs += $spec[0].Split(' ')
    if ($All -and $mode -notin 'path','stash') { throw 'This action does not accept -All.' }
    if ($File) {
        if (!$pathMode -or $hasValue) { throw 'Use one path only for file operations.' }
        $Value = $File
        $hasValue = $true
    }
    if ($All -and $mode -eq 'stash') {
        $gitArgs += '-u'
    } elseif ($All) {
        if ($hasValue) { throw 'Choose a path or -All, not both.' }
        $Value = '.'
        $hasValue = $true
    }
    if ((!$hasValue -and $mode -in 'required','commitId','path','pathOnly') -or
        ($hasValue -and $mode -eq 'none')) {
        throw "Usage: .\ega $Action $($spec[2])"
    }
    if ($hasValue) {
        if ($mode -eq 'index') {
            if ($Value -notmatch '^[0-9]+$') { throw 'Use a stash number, for example: .\ega stash-show 0' }
            $Value = "stash@{$Value}"
        } elseif ($mode -eq 'stash') {
            $gitArgs += '-m'
        } elseif (!$pathMode -and $Value.StartsWith('-')) {
            throw 'Expected a branch, tag or revision, not a Git option.'
        }
        if ($mode -eq 'commitId') {
            $Value = Invoke-ProjectTool git @('rev-parse','--verify','--end-of-options',"$Value^{commit}")
        }
        if ($Action -in 'tag','push-tag') {
            $null = Invoke-ProjectTool git @('check-ref-format',"refs/tags/$Value")
        }
        $gitArgs += $Value
    }
    Invoke-ProjectTool git $gitArgs
}

function Show-ProjectHelp {
    param([string]$Topic)
    $usage = [ordered]@{
        'build'       = @('build [Debug|Release]', '增量构建，默认 Debug。只输入 .\ega 也会执行此命令。')
        'rebuild'     = @('rebuild [Debug|Release]', '清理所选预设的编译产物后重新构建，默认 Debug。')
        'test'        = @('test [Debug|Release]', '构建固件，检查功率输出锁定和中断向量，再运行主机数据测试。')
        'package'     = @('package [Release|Debug]', '构建并测试，默认 Release。将 ELF、HEX、BIN、MAP 和 SHA-256 清单打包到 build/packages。')
        'check-env'   = @('check-env', '检查工具路径、版本、CMake 预设和 Git 远端配置，不连接网络。')
        'status'      = @('status', '预览当前分支、已暂存、未暂存及未跟踪的文件，不修改仓库。')
        'commit'      = @('commit "提交说明" [-File 文件路径 | -All]', '创建本地提交，不推送。默认仅提交已暂存的文件。')
        'push'        = @('push', '将当前分支的已有提交推送至 origin 的同名分支，并设置上游。')
        'commit-push' = @('commit-push "提交说明" [-File 文件路径 | -All] [-Preset Release]', '先构建并测试工作区，默认 Debug。通过后提交并推送，任一步失败即停止。')
    }
    foreach ($name in $gitCommands.Keys) {
        $entry = $gitCommands[$name]
        $usage[$name] = @(("$name " + $entry[2]).Trim(), $entry[3])
    }
    Write-Host 'RM27 PowerControl | VS Code PowerShell 终端'
    foreach ($name in $usage.Keys) {
        if ($Topic -ne 'help' -and $Topic -ne $name) { continue }
        if ($Topic -eq 'help') {
            switch ($name) {
                'build'    { Write-Host '【构建和测试】' }
                'status'   { Write-Host '【状态、提交和推送】' }
                'branches' { Write-Host '【分支和同步】' }
                'add'      { Write-Host '【暂存、差异和历史】' }
                'stash'    { Write-Host '【临时保存】' }
                'merge'    { Write-Host '【合并、变基和撤销提交】' }
                'tags'     { Write-Host '【版本标签】' }
            }
        }
        Write-Host (".\ega " + $usage[$name][0]) -ForegroundColor Cyan
        Write-Host ("    " + $usage[$name][1])
    }
    if ($Topic -in 'help','commit','commit-push') {
        Write-Host '单文件示例：.\ega commit "更新说明" -File README.md'
        Write-Host '-File 提交指定文件的全部工作区改动，保留其他文件的暂存状态。'
        Write-Host '-All 会先执行 git add -A，包含新增、修改和删除。建议先用 .\ega status 检查。'
        Write-Host '若推送失败，本地提交会保留。解决问题后运行 .\ega push 即可。'
    }
    if ($Topic -eq 'help') {
        Write-Host '方括号表示可选参数。输入 .\ega rebuild Release 可完整重建发布版。'
        Write-Host '查看单个命令说明可用 .\ega switch -help 或 .\ega pull -help。'
    }
}

Push-Location -LiteralPath $PSScriptRoot
try {
    if ($Help -or $Action -eq 'help') {
        if (!$PSBoundParameters.ContainsKey('Action')) { $Action = 'help' }
        Show-ProjectHelp $Action
        return
    }
    if ($gitCommands.Contains($Action)) {
        Invoke-GitAction
        return
    }
    $committing = $Action -in 'commit','commit-push'
    if (($All -or $File) -and !$committing) { throw 'Only commit and commit-push accept -File or -All.' }
    if ($All -and $File) { throw 'Choose either -File or -All.' }
    if ($File) {
        $File = $File.Replace('\','/') -replace '^\./',''
        if ([string]::IsNullOrWhiteSpace($File) -or (Test-Path -LiteralPath $File -PathType Container)) {
            throw 'Specify one file, not a directory.'
        }
    }
    if ($Action -eq 'check-env') { Test-ProjectEnvironment; return }
    $buildAction = $Action -in 'build','rebuild','test','package'
    if ($buildAction -and $PSBoundParameters.ContainsKey('Value')) {
        if ($PSBoundParameters.ContainsKey('Preset')) { throw 'Specify the preset only once.' }
        $Preset = $Value
    } elseif ($Action -eq 'package' -and !$PSBoundParameters.ContainsKey('Preset')) {
        $Preset = 'Release'
    }
    if (!$committing -and !$buildAction -and $PSBoundParameters.ContainsKey('Value')) {
        throw 'Only commit and commit-push accept a message or -All. Use -Preset for the build type.'
    }
    if ($committing -and [string]::IsNullOrWhiteSpace($Value)) {
        throw 'A non-empty commit message is required.'
    }
    if ($committing -or $Action -eq 'push') {
        $null = Invoke-ProjectTool git @('symbolic-ref','--quiet','--short','HEAD')
        if ($Action -ne 'commit') {
            $null = Invoke-ProjectTool git @('remote','get-url','--push','origin')
        }
        if ($Action -eq 'commit-push' -and $File) {
            Write-Warning 'Tests use the working tree. Only the selected file will be committed.'
        } elseif ($Action -eq 'commit-push' -and !$All -and (Invoke-ProjectTool git @('diff','--name-only'))) {
            Write-Warning 'Tests use the working tree. Only staged changes will be committed.'
        }
    }
    if ($buildAction -or $Action -eq 'commit-push') {
        $Preset = (Get-Content -Raw CMakePresets.json | ConvertFrom-Json).buildPresets.name |
            Where-Object { $_ -eq $Preset } | Select-Object -First 1
        if (!$Preset) { throw 'Unknown build preset. Check CMakePresets.json.' }
        Build-Firmware
    }
    if ($Action -in 'test','package','commit-push') { Test-Firmware }
    if ($Action -eq 'package') { Export-FirmwarePackage }
    if ($committing) { Save-ProjectCommit }
    if ($Action -in 'push','commit-push') { Push-ProjectBranch }
    if ($Action -in 'status','commit','push','commit-push') {
        Invoke-ProjectTool git @('-c','core.quotePath=false','status','--short','--branch')
    }
    if ($Action -eq 'status') {
        Write-Host 'Staged changes:'
        Invoke-ProjectTool git @('--no-pager','-c','core.quotePath=false','diff','--cached','--stat')
        Write-Host 'Unstaged changes to tracked files:'
        Invoke-ProjectTool git @('--no-pager','-c','core.quotePath=false','diff','--stat')
    }
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
finally {
    Pop-Location
}
