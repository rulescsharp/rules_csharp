using System;
using System.Threading.Tasks;
using Examples.Grpc;
using Grpc.Core;

public static class GreeterServiceTest
{
    private sealed class GreeterService : Greeter.GreeterBase
    {
        public override Task<HelloReply> SayHello(HelloRequest request, ServerCallContext context) =>
            Task.FromResult(new HelloReply { Message = $"Hello, {request.Name}!" });
    }

    public static int Main()
    {
        var reply = new GreeterService().SayHello(new HelloRequest { Name = "gRPC" }, null!).Result;
        if (reply.Message != "Hello, gRPC!" || Greeter.Descriptor.FullName != "examples.grpc.Greeter")
        {
            Console.Error.WriteLine($"Unexpected {reply.Message} from {Greeter.Descriptor.FullName}");
            return 1;
        }
        return 0;
    }
}
