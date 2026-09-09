$p = Get-Process -Id 27964 -ErrorAction SilentlyContinue
if ($p) {
  "StartTime: $($p.StartTime)"
  "Path: $($p.Path)"
  "Title: $($p.MainWindowTitle)"
} else {
  "Process 27964 not found"
}
