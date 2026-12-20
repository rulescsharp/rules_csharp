using System.Linq;
using System.Xml.Linq;
using Microsoft.VisualStudio.TestTools.UnitTesting;
using RulesCsharp.Tools;

namespace RulesCsharp.IntegrationTests;

// test.xml must show why a vstest run failed, since Bazel only writes its own error case when there's no test.xml.
[TestClass]
public class VstestLauncherTest
{
    const string Ns = "http://microsoft.com/schemas/VisualStudio/TeamTest/2010";

    static XElement Suite(string results, string runInfos, int exitCode)
    {
        var trx = XDocument.Parse(
            "<TestRun xmlns='" + Ns + "'><ResultSummary outcome='Failed'><RunInfos>" + runInfos + "</RunInfos></ResultSummary>" +
            "<TestDefinitions><UnitTest id='1'><TestMethod className='Gamma' /></UnitTest></TestDefinitions>" +
            "<Results>" + results + "</Results></TestRun>");
        return VstestLauncher.ToJUnit(trx, "suite", exitCode).Root!.Element("testsuite")!;
    }

    const string Failed = "<UnitTestResult testId='1' testName='B' outcome='Failed' duration='00:00:00.01'>" +
        "<Output><ErrorInfo><Message>boom</Message></ErrorInfo></Output></UnitTestResult>";
    const string Crash = "<RunInfo outcome='Error'><Text>The active test run was aborted. Reason: Test host process crashed\nProcess terminated.</Text></RunInfo>";

    [TestMethod]
    public void AbortedRunGetsAnError()
    {
        var suite = Suite("", Crash, 1);
        Assert.AreEqual("1", (string?)suite.Attribute("tests"));
        Assert.AreEqual("1", (string?)suite.Attribute("errors"));
        var error = suite.Element("testcase")!.Element("error")!;
        Assert.AreEqual("The active test run was aborted. Reason: Test host process crashed", (string?)error.Attribute("message"));
        StringAssert.Contains(error.Value, "Process terminated.");
    }

    [TestMethod]
    public void AbortAfterAFailureKeepsBoth()
    {
        var suite = Suite(Failed, Crash, 1);
        Assert.AreEqual("2", (string?)suite.Attribute("tests"));
        Assert.AreEqual("1", (string?)suite.Attribute("failures"));
        Assert.AreEqual("1", (string?)suite.Attribute("errors"));
    }

    [TestMethod]
    public void PlainFailureGetsNoError()
    {
        var suite = Suite(Failed, "", 1);
        Assert.AreEqual("1", (string?)suite.Attribute("tests"));
        Assert.AreEqual("0", (string?)suite.Attribute("errors"));
        Assert.AreEqual("boom", (string?)suite.Element("testcase")!.Element("failure")!.Attribute("message"));
    }

    [TestMethod]
    public void FailedRunWithoutFailuresShowsItsWarnings()
    {
        var suite = Suite("", "<RunInfo outcome='Warning'><Text>No test matches the given testcase filter</Text></RunInfo>", 1);
        Assert.AreEqual("1", (string?)suite.Attribute("errors"));
        Assert.AreEqual("No test matches the given testcase filter", (string?)suite.Descendants("error").Single().Attribute("message"));
        Assert.AreEqual("vstest exited with code 2", (string?)Suite("", "", 2).Descendants("error").Single().Attribute("message"));
    }

    [TestMethod]
    public void PassingRunHasNoError()
    {
        var suite = Suite("<UnitTestResult testId='1' testName='A' outcome='Passed' duration='00:00:00.01' />",
            "<RunInfo outcome='Warning'><Text>a warning</Text></RunInfo>", 0);
        Assert.AreEqual("1", (string?)suite.Attribute("tests"));
        Assert.AreEqual("0", (string?)suite.Attribute("errors"));
    }
}
