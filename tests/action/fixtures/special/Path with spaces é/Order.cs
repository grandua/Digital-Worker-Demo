namespace Shop;

public sealed class Order
{
    public decimal Total { get; set; }
    public decimal Tax { get; set; }
}

public sealed class Invoice
{
    public decimal Sum(Order order) => order.Total + order.Tax;

    public void Record(Order order, Ledger ledger) => ledger.Post(order.Total, order.Tax);
}

public sealed class Ledger
{
    public void Post(decimal total, decimal tax)
    {
    }
}
