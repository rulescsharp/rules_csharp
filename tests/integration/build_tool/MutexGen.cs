using System.IO;
using System.Threading;

// Holds a named mutex, as log4net and single instance guards do, while it writes the file named by the first argument.
using var mutex = new Mutex(false, "rules_csharp_build_tool");
mutex.WaitOne();
File.WriteAllText(args[0], "generated under a named mutex\n");
mutex.ReleaseMutex();
