public class MvcLib
{
    // Only the implementation assembly refers to MVC.
    public void Show()
    {
        System.Console.WriteLine(typeof(Microsoft.AspNetCore.Mvc.ControllerBase));
    }
}
