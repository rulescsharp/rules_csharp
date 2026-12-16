using System;

namespace Shapes;

public sealed record Circle(double Radius)
{
    public double Area => Math.PI * Radius * Radius;
}
