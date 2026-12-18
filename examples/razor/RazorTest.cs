using Microsoft.AspNetCore.Components;
using Microsoft.AspNetCore.Components.Web;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.Extensions.Logging.Abstractions;
using RulesCsharp.Examples.Razor;

var services = new ServiceCollection();
services.AddSingleton<ILoggerFactory>(NullLoggerFactory.Instance);
await using var provider = services.BuildServiceProvider();
await using var renderer = new HtmlRenderer(provider, provider.GetRequiredService<ILoggerFactory>());
var html = await renderer.Dispatcher.InvokeAsync(async () =>
{
    var parameters = ParameterView.FromDictionary(new Dictionary<string, object?> { ["Name"] = "Bazel  rules" });
    return (await renderer.RenderComponentAsync<Hello>(parameters)).ToHtmlString();
});
Console.WriteLine(html);

var builder = WebApplication.CreateSlimBuilder();
builder.WebHost.UseUrls("http://127.0.0.1:0");
builder.Logging.ClearProviders();
builder.Services.AddRazorPages();
await using var app = builder.Build();
app.MapRazorPages();
await app.StartAsync();
var address = app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.First();
using var client = new HttpClient();
using var response = await client.GetAsync(address + "/");
var page = await response.Content.ReadAsStringAsync();
Console.WriteLine($"{(int)response.StatusCode} {page}");
await app.StopAsync();
return html == "<p>Hello, Bazel rules!</p>" && response.IsSuccessStatusCode && page.Contains("<h1>Index 2</h1>") ? 0 : 1;
