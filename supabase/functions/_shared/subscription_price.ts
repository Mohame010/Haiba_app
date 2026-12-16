export function getPayableSubscriptionPrice(plan: {
  price: number | string;
  new_price: number | string | null;
  is_discount: boolean;
}): number {
  const regularPrice = Number(plan.price);
  const discountedPrice = Number(plan.new_price);
  return plan.is_discount === true && plan.new_price != null &&
      Number.isFinite(discountedPrice) && discountedPrice > 0 &&
      discountedPrice < regularPrice
    ? discountedPrice
    : regularPrice;
}
