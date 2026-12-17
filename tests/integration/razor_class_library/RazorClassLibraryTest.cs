using System;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Microsoft.AspNetCore.Components;
using Microsoft.AspNetCore.Components.Web;
using Microsoft.Extensions.Logging.Abstractions;

// A library built with sdk = "Microsoft.NET.Sdk.Razor" compiles its component, and a dependent renders it.
var services = new ServiceCollection();
services.AddSingleton<ILoggerFactory>(NullLoggerFactory.Instance);
await using var provider = services.BuildServiceProvider();
await using var renderer = new HtmlRenderer(provider, provider.GetRequiredService<ILoggerFactory>());
var html = await renderer.Dispatcher.InvokeAsync(async () => (await renderer.RenderComponentAsync<RazorClassLibrary.Component1>(ParameterView.Empty)).ToHtmlString());
Console.WriteLine(html);
return html.Contains("<div class=\"my-component\">", StringComparison.Ordinal) && html.Contains("Razor class library", StringComparison.Ordinal) ? 0 : 1;
