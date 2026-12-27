using Greeter;
using Xunit;

public class GreetingTests
{
    [Fact]
    public void GreetsByName()
    {
        Assert.Equal("Hello, Ada!", Greeting.For("Ada"));
    }

    [Fact]
    public void TrimsTheName()
    {
        Assert.Equal("Hello, Ada!", Greeting.For(" Ada "));
    }
}
