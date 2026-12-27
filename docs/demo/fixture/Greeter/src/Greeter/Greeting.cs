namespace Greeter;

public static class Greeting
{
    // The demo fixes this deliberate defect: the name keeps its spaces.
    public static string For(string name) => $"Hello, {name}!";
}
