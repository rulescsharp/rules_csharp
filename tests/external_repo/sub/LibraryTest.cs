using Microsoft.VisualStudio.TestTools.UnitTesting;

namespace RulesCsharp.ExternalRepoTests;

[TestClass]
public class LibraryTest
{
    [TestMethod]
    public void Runs() => Assert.AreEqual(4, 2 + 2);
}
