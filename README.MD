# Folder Comparison Tool

A powerful PowerShell script that compares directories across multiple servers and generates detailed HTML reports with visual diffs.

## Features

- **Multi-Server Comparison**: Compare directories across multiple servers simultaneously
- **Visual HTML Reports**: Generate beautiful, interactive HTML reports with side-by-side diffs
- **Word-Level Diffing**: See exact changes with word-level highlighting
- **Collapsible Directories**: Navigate large directory structures easily with expandable sections
- **Comprehensive Statistics**: Get summary statistics of changes (added, modified, deleted files)
- **Standalone Operation**: No external dependencies - just PowerShell

## Quick Start

1. **Prepare your configuration** by editing `input.txt`
2. **Run the comparison**:
   ```bash
   pwsh ./clean.ps1 ; pwsh ./folder_comparison_tool.ps1
   ```

## Prerequisites

- PowerShell 5.1 or later
- Network access to the servers you want to compare
- Appropriate permissions to read the directories being compared

## Configuration

Create an `input.txt` file with the following format:

```ini
# Server names (comma-separated)
servers = server1,server2,server3

# Application name
appname = MyApplication

# Base directories (optional)
BASE_OLD_DIR = old/deployments
BASE_NEW_DIR = new/deployments
```

## Input File Options

| Parameter | Description | Required |
|-----------|-------------|----------|
| `servers` | Comma-separated list of server names | Yes |
| `appname` | Name of your application | Yes |
| `BASE_OLD_DIR` | Base directory for old version (relative to D:\) | No |
| `BASE_NEW_DIR` | Base directory for new version (relative to D:\) | No |

## Directory Structure

The tool expects directories in this format on each server:
```
D:\{BASE_OLD_DIR}\{appname}\  # Old version
D:\{BASE_NEW_DIR}\{appname}\  # New version
```

If `BASE_OLD_DIR` or `BASE_NEW_DIR` are not specified, it looks directly in `D:\{appname}\`

## Output

The tool creates a `reports` directory with the following structure:
```
reports/
└── {appname}/
    ├── server1.html          # Main HTML report
    ├── server1.files/        # Individual diff files
    │   ├── added_file.html
    │   ├── modified_file.html
    │   └── deleted_file.html
    ├── server2.html
    └── server2.files/
```

## Report Features

- **Color-coded changes**: Added (green), modified (yellow), deleted (red)
- **Side-by-side comparison**: View old and new versions simultaneously
- **Word-level highlighting**: See exact text changes within lines
- **Directory navigation**: Expand/collapse directories to focus on relevant changes
- **File statistics**: Summary of changes at a glance
- **Direct file links**: Click any file to view detailed differences

## Usage Examples

### Basic comparison:
```bash
pwsh ./folder_comparison_tool.ps1
```

### Custom configuration file:
```bash
pwsh ./folder_comparison_tool.ps1 -ConfigFile "my_config.txt"
```

### Clean and run:
```bash
pwsh ./clean.ps1 ; pwsh ./folder_comparison_tool.ps1
```

## Cleaning Output

Use the included `clean.ps1` script to remove previous reports:
```bash
pwsh ./clean.ps1
```

This removes the entire `reports` directory to ensure clean runs.

## Troubleshooting

### Common Issues:

1. **"Configuration file not found"**
   - Ensure `input.txt` exists in the same directory as the script

2. **"servers and appname must be defined"**
   - Check your `input.txt` format and ensure these values are set

3. **Directory not found errors**
   - Verify server names are correct and accessible
   - Check that the directories exist on the target servers
   - Ensure you have proper permissions to access the directories

4. **Network connectivity issues**
   - Verify you can access the servers via UNC paths (\\server\D$\)

### Logging:

The script generates detailed logs in the same directory:
- `folder_comparison_YYYYMMDD_HHMMSS.log` - Detailed execution log

## Customization

You can modify the script to:

- Change color schemes in the HTML output
- Adjust comparison algorithms
- Add additional file types to ignore
- Modify the report format and styling

## Support

For issues and questions:
1. Check the log files for detailed error information
2. Verify your configuration file format
3. Ensure network connectivity to all servers

## License

This tool is provided as-is for internal use.