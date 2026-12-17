using System.IO;

// Copies the files after the first argument into the directory the first argument names, for directory_library.
Directory.CreateDirectory(args[0]);
foreach (var file in args[1..])
    File.Copy(file, Path.Combine(args[0], Path.GetFileName(file)));
