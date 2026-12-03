// Runs only if the runner finds the app and its runtime from this repository's runfiles directory.
return typeof(object).Assembly.GetName().Name == "System.Private.CoreLib" ? 0 : 1;
