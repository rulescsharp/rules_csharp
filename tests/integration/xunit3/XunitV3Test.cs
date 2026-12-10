using Xunit;

namespace XunitV3;

public class XunitV3Test
{
    [Fact]
    public void Adds() => Assert.Equal(4, 2 + 2);

    [Theory]
    [InlineData(1)]
    [InlineData(2)]
    public void Positive(int value) => Assert.True(value > 0);
}
