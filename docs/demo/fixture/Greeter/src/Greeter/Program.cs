using Greeter;

Console.Write("Your name: ");
var name = Console.ReadLine() ?? "";
Console.WriteLine(Greeting.For(name));
