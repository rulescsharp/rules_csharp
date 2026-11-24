using System;
using System.Runtime.CompilerServices;

namespace IntegrationTests;

public static class Thrower
{
    [MethodImpl(MethodImplOptions.NoInlining)]
    public static void Boom() => throw new InvalidOperationException("boom");
}
