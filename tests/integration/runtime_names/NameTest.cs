using Microsoft.VisualStudio.TestTools.UnitTesting;

namespace RulesCsharp.IntegrationTests;

[TestClass]
public class NameTest
{
    [TestMethod]
    public void Runs() => Assert.AreEqual(4, 2 + 2);
}
