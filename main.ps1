# folder_comparison_tool.ps1
# Standalone PowerShell script for folder comparison and HTML report generation
param(
    [string]$ConfigFile = "input.txt"
)

# Logging configuration
$LogFile = "folder_comparison_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
$Global:LogIndentLevel = 0
$Global:LogIndentString = "  "

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO",
        [switch]$NoIndent
    )
    
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $indent = if (-not $NoIndent) { $Global:LogIndentString * $Global:LogIndentLevel } else { "" }
    $logMessage = "$timestamp [$Level] $indent$Message"
    
    Write-Host $logMessage -ForegroundColor $(switch ($Level) {
            "ERROR" { "Red" }
            "WARNING" { "Yellow" }
            "SUCCESS" { "Green" }
            "DEBUG" { "Gray" }
            default { "White" }
        })
    
    Add-Content -Path $LogFile -Value $logMessage -Encoding UTF8
}

function Enter-LogScope {
    param([string]$ScopeName)
    Write-Log "BEGIN: $ScopeName" -NoIndent
    $Global:LogIndentLevel++
}

function Exit-LogScope {
    param([string]$ScopeName)
    $Global:LogIndentLevel--
    if ($Global:LogIndentLevel -lt 0) { $Global:LogIndentLevel = 0 }
    Write-Log "END: $ScopeName" -NoIndent
}

# Initialize logging
Write-Log "Starting Folder Comparison Tool" -Level "INFO" -NoIndent
Write-Log "Log file: $((Get-Location).Path)\$LogFile" -Level "INFO" -NoIndent

# Function to read configuration from input.txt
function Read-Config {
    param([string]$FilePath)
    
    Enter-LogScope "Read-Config"
    Write-Log "Reading configuration from: $FilePath"
    
    $config = @{}
    try {
        if (-not (Test-Path $FilePath)) {
            Write-Log "Configuration file '$FilePath' not found." -Level "ERROR"
            return $null
        }
        
        $fileInfo = Get-Item $FilePath
        Write-Log "Configuration file size: $($fileInfo.Length) bytes, Last modified: $($fileInfo.LastWriteTime)"
        
        $content = Get-Content $FilePath
        Write-Log "Found $($content.Count) lines in configuration file"
        
        $configLines = 0
        foreach ($line in $content) {
            $line = $line.Trim()
            if ($line -and -not $line.StartsWith('#')) {
                if ($line.Contains('=')) {
                    $parts = $line.Split('=', 2)
                    $key = $parts[0].Trim()
                    $value = $parts[1].Trim()
                    
                    if ($key -eq 'servers') {
                        $servers = @($value.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                        $config['servers'] = $servers
                        Write-Log "Found $($servers.Count) server(s): $($servers -join ', ')"
                    }
                    else {
                        $config[$key] = $value
                        Write-Log "Config setting: $key = $value" -Level "DEBUG"
                    }
                    $configLines++
                }
                else {
                    Write-Log "Skipping malformed line (no '='): $line" -Level "WARNING"
                }
            }
        }
        
        Write-Log "Successfully parsed $configLines configuration lines"
        Exit-LogScope "Read-Config"
        return $config
    }
    catch {
        Write-Log "Error reading configuration file: $_" -Level "ERROR"
        Exit-LogScope "Read-Config"
        return $null
    }
}

# Function to create/clean diff directory
function Initialize-DiffDirectory {
    param(
        [string]$OutputBaseDir,
        [string]$ServerName
    )
    
    Enter-LogScope "Initialize-DiffDirectory"
    Write-Log "Initializing diff directory for server: $ServerName"
    
    $filesDir = Join-Path $OutputBaseDir "$ServerName.files"
    Write-Log "Target directory: $filesDir"
    
    if (Test-Path $filesDir) {
        Write-Log "Directory exists, cleaning up..."
        try {
            $itemCount = (Get-ChildItem $filesDir -Recurse | Measure-Object).Count
            Remove-Item $filesDir -Recurse -Force
            Write-Log "Removed $itemCount existing items"
        }
        catch {
            Write-Log "Error cleaning directory: $_" -Level "ERROR"
            Exit-LogScope "Initialize-DiffDirectory"
            return $null
        }
    }
    
    try {
        $newDir = New-Item -ItemType Directory -Path $filesDir -Force
        Write-Log "Successfully created directory: $($newDir.FullName)" -Level "SUCCESS"
        Exit-LogScope "Initialize-DiffDirectory"
        return $filesDir
    }
    catch {
        Write-Log "Error creating directory: $_" -Level "ERROR"
        Exit-LogScope "Initialize-DiffDirectory"
        return $null
    }
}

# Function to generate HTML diff between two files
function Create-DiffHtml {
    param(
        [string]$NewPath,
        [string]$OldPath,
        [string]$HtmlPath
    )
    
    Enter-LogScope "Create-DiffHtml"
    $fileName = [System.IO.Path]::GetFileName($NewPath)
    if (-not $fileName) { $fileName = [System.IO.Path]::GetFileName($OldPath) }
    Write-Log "Generating diff for: $fileName"
    
    try {
        $fromLines = @()
        $toLines = @()
        
        $fromFile = if ($OldPath -and (Test-Path $OldPath)) { "$OldPath (Old)" } else { "(File did not exist)" }
        $toFile = if ($NewPath -and (Test-Path $NewPath)) { "$NewPath (New)" } else { "(File was deleted)" }
        
        Write-Log "Source: $fromFile"
        Write-Log "Target: $toFile"
        
        if ($OldPath -and (Test-Path $OldPath)) {
            $fromLines = Get-Content $OldPath -Encoding UTF8 -ErrorAction SilentlyContinue
            Write-Log "Old file has $($fromLines.Count) lines" -Level "DEBUG"
        }
        else {
            Write-Log "Old file does not exist" -Level "DEBUG"
        }
        
        if ($NewPath -and (Test-Path $NewPath)) {
            $toLines = Get-Content $NewPath -Encoding UTF8 -ErrorAction SilentlyContinue
            Write-Log "New file has $($toLines.Count) lines" -Level "DEBUG"
        }
        else {
            Write-Log "New file does not exist" -Level "DEBUG"
        }
        
        $diffHtml = Generate-HtmlDiff -FromLines $fromLines -ToLines $toLines -FromDesc $fromFile -ToDesc $toFile
        
        Set-Content -Path $HtmlPath -Value $diffHtml -Encoding UTF8
        Write-Log "Diff HTML generated successfully: $HtmlPath" -Level "SUCCESS"
        Exit-LogScope "Create-DiffHtml"
        return $true
    }
    catch {
        Write-Log "Could not generate diff for $fileName : $_" -Level "ERROR"
        Exit-LogScope "Create-DiffHtml"
        return $false
    }
}

# Function to generate word-level diff using Myers diff algorithm
function Get-WordLevelDiff {
    param(
        [string]$Text1,
        [string]$Text2
    )
    
    Enter-LogScope "Get-WordLevelDiff"
    Write-Log "Generating word-level diff (Text1: $($Text1.Length) chars, Text2: $($Text2.Length) chars)" -Level "DEBUG"
    
    # Simple word-based diff implementation
    $words1 = $Text1 -split '(\s+)'
    $words2 = $Text2 -split '(\s+)'
    
    Write-Log "Split into $($words1.Count) words vs $($words2.Count) words" -Level "DEBUG"
    
    $diffResult = @()
    
    $i = 0
    $j = 0
    
    while ($i -lt $words1.Count -or $j -lt $words2.Count) {
        if ($i -lt $words1.Count -and $j -lt $words2.Count -and $words1[$i] -eq $words2[$j]) {
            # Words match
            $diffResult += @{
                Type  = 'equal'
                Value = $words1[$i]
            }
            $i++
            $j++
        }
        else {
            # Look ahead to find the next match
            $foundMatch = $false
            $lookAhead = 1
            
            while ($lookAhead -le 10 -and -not $foundMatch) {
                if ($i + $lookAhead -lt $words1.Count -and $j -lt $words2.Count -and $words1[$i + $lookAhead] -eq $words2[$j]) {
                    # Words from text1 were deleted
                    for ($k = 0; $k -lt $lookAhead; $k++) {
                        $diffResult += @{
                            Type  = 'delete'
                            Value = $words1[$i + $k]
                        }
                    }
                    $i += $lookAhead
                    $foundMatch = $true
                }
                elseif ($i -lt $words1.Count -and $j + $lookAhead -lt $words2.Count -and $words1[$i] -eq $words2[$j + $lookAhead]) {
                    # Words were added to text2
                    for ($k = 0; $k -lt $lookAhead; $k++) {
                        $diffResult += @{
                            Type  = 'add'
                            Value = $words2[$j + $k]
                        }
                    }
                    $j += $lookAhead
                    $foundMatch = $true
                }
                else {
                    $lookAhead++
                }
            }
            
            if (-not $foundMatch) {
                # No match found, treat as change
                if ($i -lt $words1.Count) {
                    $diffResult += @{
                        Type  = 'delete'
                        Value = $words1[$i]
                    }
                    $i++
                }
                if ($j -lt $words2.Count) {
                    $diffResult += @{
                        Type  = 'add'
                        Value = $words2[$j]
                    }
                    $j++
                }
            }
        }
    }
    
    Write-Log "Generated diff with $($diffResult.Count) segments" -Level "DEBUG"
    Exit-LogScope "Get-WordLevelDiff"
    return $diffResult
}

# Function to generate HTML diff with word-level highlighting
function Generate-HtmlDiff {
    param(
        [array]$FromLines,
        [array]$ToLines,
        [string]$FromDesc,
        [string]$ToDesc
    )
    
    Enter-LogScope "Generate-HtmlDiff"
    Write-Log "Generating HTML diff (From: $($FromLines.Count) lines, To: $($ToLines.Count) lines)"
    
    $html = @"
<!DOCTYPE html>
<html>
<head>
    <meta charset="utf-8">
    <title>File Comparison</title>
    <style>
        body { font-family: Consolas, Monaco, 'Courier New', monospace; font-size: 12px; }
        table { border-collapse: collapse; width: 100%; }
        th { background-color: #f0f0f0; padding: 4px; text-align: left; }
        td { padding: 2px 4px; vertical-align: top; }
        .diff-add { background-color: #ddffdd; }
        .diff-remove { background-color: #ffdddd; }
        .diff-change { background-color: #ffffcc; }
        .diff-word-add { background-color: #aaffaa; }
        .diff-word-remove { background-color: #ffaaaa; }
        .line-number { 
            background-color: #f0f0f0; 
            text-align: right; 
            color: #666; 
            padding: 2px 8px; 
            border-right: 1px solid #ccc;
            user-select: none;
            -webkit-user-select: none;
            -moz-user-select: none;
            -ms-user-select: none;
        }
        .diff-content { 
            white-space: pre-wrap; 
            word-wrap: break-word;
            user-select: text;
            -webkit-user-select: text;
            -moz-user-select: text;
            -ms-user-select: text;
        }
        .content-cell {
            width: 50%;
        }
        .diff-inline {
            display: inline;
        }
    </style>
</head>
<body>
    <table>
        <tr><th colspan="2">$FromDesc</th><th colspan="2">$ToDesc</th></tr>
        <tr><th>Line</th><th>Content</th><th>Line</th><th>Content</th></tr>
"@
    # Process line by line
    $maxLines = [Math]::Max($FromLines.Count, $ToLines.Count)
    $diffLines = 0
    
    for ($lineNum = 0; $lineNum -lt $maxLines; $lineNum++) {
        $fromLine = if ($lineNum -lt $FromLines.Count) { $FromLines[$lineNum] } else { $null }
        $toLine = if ($lineNum -lt $ToLines.Count) { $ToLines[$lineNum] } else { $null }
        
        $fromHtml = ""
        $toHtml = ""
        
        if ($fromLine -eq $toLine) {
            # Lines are identical
            $fromHtml = [System.Web.HttpUtility]::HtmlEncode($fromLine)
            $toHtml = [System.Web.HttpUtility]::HtmlEncode($toLine)
            
            $html += "<tr>
                <td class='line-number'>$($lineNum + 1)</td>
                <td class='diff-content'>$fromHtml</td>
                <td class='line-number'>$($lineNum + 1)</td>
                <td class='diff-content'>$toHtml</td>
            </tr>"
        }
        elseif ($fromLine -eq $null) {
            # Line was added
            $toHtml = [System.Web.HttpUtility]::HtmlEncode($toLine)
            $diffLines++
            
            $html += "<tr class='diff-add'>
                <td class='line-number'></td>
                <td class='diff-content'></td>
                <td class='line-number'>$($lineNum + 1)</td>
                <td class='diff-content'>$toHtml</td>
            </tr>"
        }
        elseif ($toLine -eq $null) {
            # Line was removed
            $fromHtml = [System.Web.HttpUtility]::HtmlEncode($fromLine)
            $diffLines++
            
            $html += "<tr class='diff-remove'>
                <td class='line-number'>$($lineNum + 1)</td>
                <td class='diff-content'>$fromHtml</td>
                <td class='line-number'></td>
                <td class='diff-content'></td>
            </tr>"
        }
        else {
            # Lines are different - generate word-level diff
            $diffLines++
            $wordDiff = Get-WordLevelDiff -Text1 $fromLine -Text2 $toLine
            
            # Build HTML for both sides
            foreach ($diffItem in $wordDiff) {
                $encodedValue = [System.Web.HttpUtility]::HtmlEncode($diffItem.Value)
                
                switch ($diffItem.Type) {
                    'equal' {
                        $fromHtml += $encodedValue
                        $toHtml += $encodedValue
                    }
                    'delete' {
                        $fromHtml += "<span class='diff-word-remove diff-inline'>$encodedValue</span>"
                    }
                    'add' {
                        $toHtml += "<span class='diff-word-add diff-inline'>$encodedValue</span>"
                    }
                }
            }
            
            $html += "<tr class='diff-change'>
                <td class='line-number'>$($lineNum + 1)</td>
                <td class='diff-content'>$fromHtml</td>
                <td class='line-number'>$($lineNum + 1)</td>
                <td class='diff-content'>$toHtml</td>
            </tr>"
        }
    }
    
    $html += @"
    </table>
    
    <script>
        // Make Ctrl+A select only the content cells of the focused side
        document.addEventListener('keydown', function(e) {
            if (e.ctrlKey && e.key === 'a') {
                e.preventDefault();
                
                // Find which side has focus
                const activeElement = document.activeElement;
                let targetCells = [];
                
                if (activeElement.closest('td:nth-child(2)')) {
                    // Focus is on left content side
                    targetCells = document.querySelectorAll('td:nth-child(2)');
                } else if (activeElement.closest('td:nth-child(4)')) {
                    // Focus is on right content side
                    targetCells = document.querySelectorAll('td:nth-child(4)');
                } else {
                    // Default behavior if not in content area
                    return;
                }
                
                const selection = window.getSelection();
                const range = document.createRange();
                
                // Select all content cells in the focused side
                targetCells.forEach((cell, index) => {
                    if (index === 0) {
                        range.setStart(cell, 0);
                    }
                    if (index === targetCells.length - 1) {
                        range.setEnd(cell, cell.childNodes.length);
                    }
                });
                
                selection.removeAllRanges();
                selection.addRange(range);
            }
        });
        
        // Add click to focus for better Ctrl+A behavior
        document.querySelectorAll('.diff-content').forEach(cell => {
            cell.addEventListener('click', function() {
                this.focus();
            });
        });
        
        // Make content cells focusable
        document.querySelectorAll('.diff-content').forEach(cell => {
            cell.setAttribute('tabindex', '-1');
        });
    </script>
</body>
</html>
"@
    
    Write-Log "Generated HTML diff with $diffLines differing lines" -Level "DEBUG"
    Exit-LogScope "Generate-HtmlDiff"
    return $html
}

# Function to generate HTML report
function Generate-HtmlReport {
    param(
        [string]$ReportPath,
        [object]$Comparison,
        [string]$NewDir,
        [string]$OldDir,
        [string]$AppName,
        [string]$DiffFilesDir
    )
    
    Enter-LogScope "Generate-HtmlReport"
    Write-Log "Generating HTML report: $ReportPath"
    
    $result = Generate-ReportBody -Comparison $Comparison -RootNew $NewDir -RootOld $OldDir -DiffFilesDir $DiffFilesDir
    $reportLines = $result.ReportLines
    $stats = $result.Stats
    
    Write-Log "Report statistics: $($stats | ConvertTo-Json -Compress)" -Level "DEBUG"
    
    $summaryStatsHtml = Generate-SummaryStats -Stats $stats
    $reportContent = $reportLines -join "`n"
    
    $finalHtml = Get-HtmlTemplate -GenerationDate (Get-Date -Format "yyyy-MM-dd HH:mm:ss") `
        -LeftDir (Resolve-Path $NewDir).Path `
        -RightDir (Resolve-Path $OldDir).Path `
        -AppName $AppName `
        -SummaryStats $summaryStatsHtml `
        -ReportBody $reportContent

    try {
        Set-Content -Path $ReportPath -Value $finalHtml -Encoding UTF8
        $fileSize = (Get-Item $ReportPath).Length
        Write-Log "HTML report generated successfully: $ReportPath ($fileSize bytes)" -Level "SUCCESS"
    }
    catch {
        Write-Log "Error saving HTML report: $_" -Level "ERROR"
    }
    
    Exit-LogScope "Generate-HtmlReport"
}

# Recursive function to generate report body with ordered display: deleted, modified, added
function Generate-ReportBody {
    param(
        [object]$Comparison,
        [string]$RootNew,
        [string]$RootOld,
        [string]$DiffFilesDir,
        [hashtable]$Stats = @{added = 0; deleted = 0; modified = 0; added_dirs = 0; deleted_dirs = 0 }
    )
    
    Enter-LogScope "Generate-ReportBody"
    Write-Log "Generating report body for directory comparison"
    
    $htmlLines = @()
    $filesDirBasename = [System.IO.Path]::GetFileName($DiffFilesDir)
    
    # Separate files and directories for proper ordering
    $deletedFiles = @()
    $deletedDirs = @()
    $addedFiles = @()
    $addedDirs = @()
    $modifiedFiles = @()
    
    # Process deleted items
    Write-Log "Processing deleted items ($($Comparison.RightOnly.Count) found)" -Level "DEBUG"
    foreach ($name in ($Comparison.RightOnly | Sort-Object)) {
        $fullPath = Join-Path $Comparison.Right $name
        $relativePath = [System.IO.Path]::GetRelativePath($RootOld, $fullPath)
        
        if (Test-Path $fullPath -PathType Leaf) {
            $deletedFiles += @{
                RelativePath = $relativePath
                FullOldPath  = $fullPath
            }
        }
        else {
            $deletedDirs += $relativePath
        }
    }
    
    # Process added items
    Write-Log "Processing added items ($($Comparison.LeftOnly.Count) found)" -Level "DEBUG"
    foreach ($name in ($Comparison.LeftOnly | Sort-Object)) {
        $fullPath = Join-Path $Comparison.Left $name
        $relativePath = [System.IO.Path]::GetRelativePath($RootNew, $fullPath)
        
        if (Test-Path $fullPath -PathType Leaf) {
            $addedFiles += @{
                RelativePath = $relativePath
                FullNewPath  = $fullPath
            }
        }
        else {
            $addedDirs += $relativePath
        }
    }
    
    # Process modified files
    Write-Log "Processing modified files ($($Comparison.DifferentFiles.Count) found)" -Level "DEBUG"
    foreach ($name in ($Comparison.DifferentFiles | Sort-Object)) {
        $newFilePath = Join-Path $Comparison.Left $name
        $oldFilePath = Join-Path $Comparison.Right $name
        $relativePath = [System.IO.Path]::GetRelativePath($RootNew, $newFilePath)
        
        $modifiedFiles += @{
            RelativePath = $relativePath
            FullNewPath  = $newFilePath
            FullOldPath  = $oldFilePath
        }
    }
    
    Write-Log "Found: $($deletedFiles.Count) deleted files, $($deletedDirs.Count) deleted dirs, $($modifiedFiles.Count) modified files, $($addedFiles.Count) added files, $($addedDirs.Count) added dirs"
    
    # Display in order: Deleted, Modified, Added
    
    # 1. Deleted files
    foreach ($file in $deletedFiles) {
        $Stats.deleted++
        $htmlLines += Create-FileEntry -ChangeType "deleted" -RelativePath $file.RelativePath -FullOldPath $file.FullOldPath -DiffFilesDir $DiffFilesDir -FilesDirBasename $filesDirBasename
    }
    
    # 2. Deleted directories
    foreach ($dir in $deletedDirs) {
        $Stats.deleted_dirs++
        $htmlLines += Create-DirEntry -ChangeType "deleted" -RelativePath $dir
    }
    
    # 3. Modified files
    foreach ($file in $modifiedFiles) {
        $Stats.modified++
        $htmlLines += Create-FileEntry -ChangeType "modified" -RelativePath $file.RelativePath -FullNewPath $file.FullNewPath -FullOldPath $file.FullOldPath -DiffFilesDir $DiffFilesDir -FilesDirBasename $filesDirBasename
    }
    
    # 4. Added files
    foreach ($file in $addedFiles) {
        $Stats.added++
        $htmlLines += Create-FileEntry -ChangeType "added" -RelativePath $file.RelativePath -FullNewPath $file.FullNewPath -DiffFilesDir $DiffFilesDir -FilesDirBasename $filesDirBasename
    }
    
    # 5. Added directories
    foreach ($dir in $addedDirs) {
        $Stats.added_dirs++
        $htmlLines += Create-DirEntry -ChangeType "added" -RelativePath $dir
    }
    
    # Recurse into subdirectories
    Write-Log "Processing $($Comparison.SubDirectories.Count) subdirectories" -Level "DEBUG"
    foreach ($subDir in $Comparison.SubDirectories.GetEnumerator() | Sort-Object Name) {
        $subResult = Generate-ReportBody -Comparison $subDir.Value -RootNew $RootNew -RootOld $RootOld -DiffFilesDir $DiffFilesDir -Stats $Stats
        $subHtmlLines = $subResult.ReportLines
        $Stats = $subResult.Stats
        
        if ($subHtmlLines.Count -gt 0) {
            $relativePath = [System.IO.Path]::GetRelativePath($RootNew, $subDir.Value.Left)
            $htmlLines += Create-CollapsibleDirSection -RelativePath $relativePath -Content ($subHtmlLines -join "")
        }
    }
    
    Write-Log "Generated $($htmlLines.Count) HTML lines for report body"
    Exit-LogScope "Generate-ReportBody"
    return @{ReportLines = $htmlLines; Stats = $Stats }
}

# Helper functions for HTML generation (unchanged from original)
function Create-FileEntry {
    param(
        [string]$ChangeType,
        [string]$RelativePath,
        [string]$FullNewPath,
        [string]$FullOldPath,
        [string]$DiffFilesDir,
        [string]$FilesDirBasename
    )
    
    $details = @{
        added    = @{icon = '+'; label = 'Added file'; color = 'added' }
        deleted  = @{icon = '-'; label = 'Deleted file'; color = 'deleted' }
        modified = @{icon = '~'; label = 'Modified file'; color = 'modified' }
    }
    
    $info = $details[$ChangeType]
    $safeFilename = $RelativePath.Replace('\', '_').Replace('/', '_')
    $diffFilename = "${ChangeType}_${safeFilename}.html"
    $diffHtmlPath = Join-Path $DiffFilesDir $diffFilename
    
    if (Create-DiffHtml -NewPath $FullNewPath -OldPath $FullOldPath -HtmlPath $diffHtmlPath) {
        $link = "<a href=`"$FilesDirBasename/$diffFilename`" target=`"_blank`" class=`"text-blue-600 hover:text-blue-800 hover:underline break-words`">$RelativePath</a>"
        $entryText = "<p class=`"text-sm font-medium text-gray-900`">$link</p>"
    }
    else {
        $entryText = "<p class=`"text-sm font-medium text-gray-900 break-words`">$RelativePath</p><p class=`"text-xs text-gray-500 italic`">Diff unavailable</p>"
    }
    
    return @"
<div class="flex items-center py-2 px-4 hover:bg-gray-50 rounded-lg">
    <span class="flex-shrink-0 h-6 w-6 flex items-center justify-center rounded-full bg-$($info.color)/20 mr-3">
        <span class="text-$($info.color) text-xs font-bold">$($info.icon)</span>
    </span>
    <div class="min-w-0 flex-1">
        $entryText
        <p class="text-xs text-gray-500">$($info.label)</p>
    </div>
</div>
"@
}

function Create-DirEntry {
    param(
        [string]$ChangeType,
        [string]$RelativePath
    )
    
    $details = @{
        added   = @{icon = '+'; label = 'Added directory'; color = 'added' }
        deleted = @{icon = '-'; label = 'Deleted directory'; color = 'deleted' }
    }
    
    $info = $details[$ChangeType]
    
    return @"
<div class="flex items-center py-2 px-4 hover:bg-gray-50 rounded-lg">
    <span class="flex-shrink-0 h-6 w-6 flex items-center justify-center rounded-full bg-$($info.color)/20 mr-3">
        <span class="text-$($info.color) text-xs font-bold">$($info.icon)</span>
    </span>
    <div class="min-w-0 flex-1">
        <p class="text-sm font-medium text-gray-900 break-words">$RelativePath/</p>
        <p class="text-xs text-gray-500">$($info.label)</p>
    </div>
</div>
"@
}

function Create-CollapsibleDirSection {
    param(
        [string]$RelativePath,
        [string]$Content
    )
    
    $uniqueId = "diff-$($RelativePath.Replace('\', '_').Replace('/', '_'))"
    
    return @"
<div class="mt-4 mb-2">
    <button class="toggle-diff flex items-center w-full text-left py-2 px-4 bg-gray-100 hover:bg-gray-200 rounded-lg" data-target="$uniqueId">
        <svg class="toggle-icon rotate-0 h-5 w-5 text-gray-500 mr-2" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20" fill="currentColor">
            <path fill-rule="evenodd" d="M7.293 14.707a1 1 0 010-1.414L10.586 10 7.293 6.707a1 1 0 011.414-1.414l4 4a1 1 0 010 1.414l-4 4a1 1 0 01-1.414 0z" clip-rule="evenodd" />
        </svg>
        <span class="text-sm font-medium text-gray-900">Directory: $RelativePath/</span>
    </button>
    <div id="$uniqueId" class="diff-container ml-6 pl-2 border-l-2 border-gray-200">
        $Content
    </div>
</div>
"@
}

function Generate-SummaryStats {
    param([hashtable]$Stats)
    
    $totalChanges = ($Stats.Values | Measure-Object -Sum).Sum
    
    if ($totalChanges -eq 0) {
        return @'
<div class="bg-green-50 border border-green-200 rounded-lg p-4 mb-6">
    <div class="flex">
        <div class="flex-shrink-0">
            <svg class="h-5 w-5 text-green-400" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20" fill="currentColor">
                <path fill-rule="evenodd" d="M10 18a8 8 0 100-16 8 8 0 000 16zm3.707-9.293a1 1 0 00-1.414-1.414L9 10.586 7.707 9.293a1 1 0 00-1.414 1.414l2 2a1 1 0 001.414 0l4-4z" clip-rule="evenodd" />
            </svg>
        </div>
        <div class="ml-3">
            <h3 class="text-sm font-medium text-green-800">No differences found</h3>
            <div class="mt-2 text-sm text-green-700"><p>The directories are identical.</p></div>
        </div>
    </div>
</div>
'@
    }
    
    return @"
<div class="bg-gray-50 border border-gray-200 rounded-lg p-4 mb-6">
    <h3 class="text-sm font-medium text-gray-800 mb-3">Summary of Changes</h3>
    <div class="grid grid-cols-2 md:grid-cols-5 gap-4">
        <div class="text-center p-3 bg-deleted/10 rounded-lg">
            <span class="block text-2xl font-bold text-deleted">$($Stats.deleted)</span>
            <span class="block text-xs font-medium text-gray-600">Files Deleted</span>
        </div>
        <div class="text-center p-3 bg-modified/10 rounded-lg">
            <span class="block text-2xl font-bold text-modified">$($Stats.modified)</span>
            <span class="block text-xs font-medium text-gray-600">Files Modified</span>
        </div>
        <div class="text-center p-3 bg-added/10 rounded-lg">
            <span class="block text-2xl font-bold text-added">$($Stats.added)</span>
            <span class="block text-xs font-medium text-gray-600">Files Added</span>
        </div>
        <div class="text-center p-3 bg-deleted/10 rounded-lg">
            <span class="block text-2xl font-bold text-deleted">$($Stats.deleted_dirs)</span>
            <span class="block text-xs font-medium text-gray-600">Dirs Deleted</span>
        </div>
        <div class="text-center p-3 bg-added/10 rounded-lg">
            <span class="block text-2xl font-bold text-added">$($Stats.added_dirs)</span>
            <span class="block text-xs font-medium text-gray-600">Dirs Added</span>
        </div>
    </div>
</div>
"@
}

function Get-HtmlTemplate {
    param(
        [string]$GenerationDate,
        [string]$LeftDir,
        [string]$RightDir,
        [string]$AppName,
        [string]$SummaryStats,
        [string]$ReportBody
    )
    
    return @"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Folder Comparison Report</title>
    <script src="https://cdn.tailwindcss.com"></script>
    <script>
        tailwind.config = {
            theme: {
                extend: {
                    colors: {
                        added: '#10B981',
                        deleted: '#EF4444',
                        modified: '#F59E0B',
                    }
                }
            }
        }
    </script>
    <style>
        .diff-container {
            max-height: 0;
            overflow: hidden;
            transition: max-height 0.3s ease-out;
        }
        
        .diff-container.open {
            max-height: 500px;
            overflow-y: auto;
        }
        
        .toggle-icon {
            transition: transform 0.3s ease;
        }
        
        .rotate-0 { transform: rotate(0deg); }
        .rotate-90 { transform: rotate(90deg); }
    </style>
</head>
<body class="bg-gray-50 text-gray-800 font-sans">
    <div class="container mx-auto px-4 py-8 max-w-6xl">
        <header class="bg-white rounded-xl shadow-sm p-6 mb-6">
            <h1 class="text-3xl font-bold text-gray-900 mb-2">Folder Comparison Report</h1>
            <div class="grid grid-cols-1 md:grid-cols-2 gap-4 mt-4">
                <div class="bg-blue-50 p-4 rounded-lg border border-blue-100">
                    <p class="text-sm font-medium text-blue-800">Generated on</p>
                    <p class="font-semibold">$GenerationDate</p>
                </div>
                <div class="bg-blue-50 p-4 rounded-lg border border-blue-100">
                    <p class="text-sm font-medium text-blue-800">App Name</p>
                    <p class="font-semibold">$AppName</p>
                </div>
                <div class="bg-blue-50 p-4 rounded-lg border border-blue-100">
                    <p class="text-sm font-medium text-blue-800">New Folder (a)</p>
                    <p class="font-mono text-sm break-words">$LeftDir</p>
                </div>
                <div class="bg-blue-50 p-4 rounded-lg border border-blue-100">
                    <p class="text-sm font-medium text-blue-800">Old Folder (b)</p>
                    <p class="font-mono text-sm break-words">$RightDir</p>
                </div>
            </div>
        </header>
        <main class="bg-white rounded-xl shadow-sm p-6">
            
            $SummaryStats
            
            <div class="mt-6">
                $ReportBody
            </div>
        </main>
        
        <footer class="mt-8 text-center text-sm text-gray-500">
            <p>Generated by Folder Comparison Tool • $GenerationDate</p>
        </footer>
    </div>
</body>
</html>
"@
}

# Function to compare directories (simplified version of filecmp.dircmp)
function Compare-Directories {
    param(
        [string]$Dir1,
        [string]$Dir2
    )
    
    Enter-LogScope "Compare-Directories"
    Write-Log "Comparing directories: '$Dir1' vs '$Dir2'"
    
    $result = @{
        Left           = $Dir1
        Right          = $Dir2
        LeftOnly       = @()
        RightOnly      = @()
        DifferentFiles = @()
        SubDirectories = @{}
    }
    
    try {
        # Get all items from both directories
        Write-Log "Scanning directory 1: $Dir1"
        $items1 = Get-ChildItem -Path $Dir1 -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log "Found $($items1.Count) items in directory 1"
        
        Write-Log "Scanning directory 2: $Dir2"
        $items2 = Get-ChildItem -Path $Dir2 -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log "Found $($items2.Count) items in directory 2"
        
        # Create relative path maps
        $map1 = @{}
        $map2 = @{}
        
        foreach ($item in $items1) {
            $relativePath = [System.IO.Path]::GetRelativePath($Dir1, $item.FullName)
            $map1[$relativePath] = $item
        }
        
        foreach ($item in $items2) {
            $relativePath = [System.IO.Path]::GetRelativePath($Dir2, $item.FullName)
            $map2[$relativePath] = $item
        }
        
        Write-Log "Mapped $($map1.Count) relative paths from directory 1, $($map2.Count) from directory 2"
        
        # Find items only in Dir1
        foreach ($path in $map1.Keys) {
            if (-not $map2.ContainsKey($path)) {
                $result.LeftOnly += $path
            }
        }
        
        # Find items only in Dir2
        foreach ($path in $map2.Keys) {
            if (-not $map1.ContainsKey($path)) {
                $result.RightOnly += $path
            }
        }
        
        Write-Log "Found $($result.LeftOnly.Count) items only in left directory, $($result.RightOnly.Count) only in right directory"
        
        # Find different files
        $fileComparisons = 0
        foreach ($path in $map1.Keys) {
            if ($map2.ContainsKey($path)) {
                $item1 = $map1[$path]
                $item2 = $map2[$path]
                
                if ($item1 -is [System.IO.FileInfo] -and $item2 -is [System.IO.FileInfo]) {
                    $fileComparisons++
                    # Compare file content
                    $hash1 = Get-FileHash -Path $item1.FullName -Algorithm MD5 -ErrorAction SilentlyContinue
                    $hash2 = Get-FileHash -Path $item2.FullName -Algorithm MD5 -ErrorAction SilentlyContinue
                    
                    if ($hash1.Hash -ne $hash2.Hash) {
                        $result.DifferentFiles += $path
                    }
                }
            }
        }
        
        Write-Log "Compared $fileComparisons files, found $($result.DifferentFiles.Count) differences"
        Write-Log "Comparison completed successfully" -Level "SUCCESS"
        
        Exit-LogScope "Compare-Directories"
        return $result
    }
    catch {
        Write-Log "Error during directory comparison: $_" -Level "ERROR"
        Exit-LogScope "Compare-Directories"
        return $result
    }
}

# Main execution
function Main {
    Enter-LogScope "Main"
    
    Write-Log "Reading configuration from: $ConfigFile"
    $config = Read-Config -FilePath $ConfigFile
    if (-not $config -or -not $config['servers'] -or -not $config['appname']) {
        Write-Log "'servers' (as a comma-separated list) and 'appname' must be defined in input.txt." -Level "ERROR"
        Exit-LogScope "Main"
        exit 1
    }
    
    $servers = $config['servers']
    $appname = $config['appname']
    $baseOldDir = if ($config['BASE_OLD_DIR']) { $config['BASE_OLD_DIR'].TrimStart('/') } else { "" }
    $baseNewDir = if ($config['BASE_NEW_DIR']) { $config['BASE_NEW_DIR'].TrimStart('/') } else { "" }
    
    Write-Log "Application: $appname"
    Write-Log "Servers to process: $($servers -join ', ')"
    Write-Log "Base old directory: $baseOldDir"
    Write-Log "Base new directory: $baseNewDir"
    
    # Create the main reports directory structure
    $outputBaseDir = Join-Path 'reports' $appname
    Write-Log "Creating output directory: $outputBaseDir"
    try {
        New-Item -ItemType Directory -Path $outputBaseDir -Force | Out-Null
        Write-Log "Output directory created successfully" -Level "SUCCESS"
    }
    catch {
        Write-Log "Error creating output directory: $_" -Level "ERROR"
        Exit-LogScope "Main"
        exit 1
    }
    
    Write-Log "Reports will be generated in: $(Resolve-Path $outputBaseDir)"
    
    $processedServers = 0
    foreach ($server in $servers) {
        Write-Log "`n--- Processing server: $server ($($processedServers + 1)/$($servers.Count)) ---" -NoIndent
        # Construct test paths
        $oldDir = "/home/beingatushar/Desktop/vanshita/frontend/src"
        $newDir = "/home/beingatushar/Desktop/vanshita/backend/src"
        
        # Construct UNC paths for Windows shares
        # $oldDir = "//$server/D`$/$(if ($baseOldDir) { "$baseOldDir/$appname" } else { $appname })"
        # $newDir = "//$server/D`$/$(if ($baseNewDir) { "$baseNewDir/$appname" } else { $appname })"
        
        Write-Log "New folder path: $newDir"
        Write-Log "Old folder path: $oldDir"
        
        # Check if directories exist
        if (-not (Test-Path $newDir -PathType Container)) {
            Write-Log "New directory not found for '$server' at '$newDir'. Skipping." -Level "WARNING"
            continue
        }
        if (-not (Test-Path $oldDir -PathType Container)) {
            Write-Log "Old directory not found for '$server' at '$oldDir'. Skipping." -Level "WARNING"
            continue
        }
        
        # Setup output directories for this server
        $reportHtmlPath = Join-Path $outputBaseDir "$server.html"
        Write-Log "Report will be saved to: $reportHtmlPath"
        
        $diffFilesDir = Initialize-DiffDirectory -OutputBaseDir $outputBaseDir -ServerName $server
        if (-not $diffFilesDir) {
            Write-Log "Failed to initialize diff directory for server $server. Skipping." -Level "ERROR"
            continue
        }
        
        Write-Log "Starting directory comparison..."
        $startTime = Get-Date
        $comparison = Compare-Directories -Dir1 $newDir -Dir2 $oldDir
        $duration = (Get-Date) - $startTime
        
        Write-Log "Comparison completed in $($duration.TotalSeconds.ToString('0.00')) seconds"
        
        # Generate and save the final HTML report
        Write-Log "Generating HTML report..."
        $reportStartTime = Get-Date
        Generate-HtmlReport -ReportPath $reportHtmlPath -Comparison $comparison `
            -NewDir $newDir -OldDir $oldDir -AppName $appname -DiffFilesDir $diffFilesDir
        $reportDuration = (Get-Date) - $reportStartTime
        
        Write-Log "Report generation completed in $($reportDuration.TotalSeconds.ToString('0.00')) seconds"
        Write-Log "Comparison finished for $server. Report saved to: $(Resolve-Path $reportHtmlPath)" -Level "SUCCESS"
        
        $processedServers++
    }
    
    if ($processedServers -eq 0) {
        Write-Log "No servers were processed successfully." -Level "WARNING"
    }
    else {
        Write-Log "All $processedServers server(s) processed." -Level "SUCCESS"
    }
    
    Write-Log "Total execution time: $(((Get-Date) - (Get-Item $LogFile).CreationTime).TotalMinutes.ToString('0.00')) minutes"
    Exit-LogScope "Main"
}

# Run the main function
try {
    Main
    Write-Log "Script completed successfully" -Level "SUCCESS" -NoIndent
}
catch {
    Write-Log "Script failed with error: $_" -Level "ERROR" -NoIndent
    exit 1
}