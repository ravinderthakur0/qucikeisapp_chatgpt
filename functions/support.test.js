const test = require("node:test");
const assert = require("node:assert/strict");
const {validPlay, validApple, verifySupport} = require("./support");

test("support rejects pending, canceled, mismatched and revoked transactions", async () => {
  const apple = {productId:"quickies_tip_5", transactionId:"42", quantity:1,
    type:"Consumable", inAppOwnershipType:"PURCHASED"};
  assert.ok(validApple(apple, apple.productId));
  assert.ok(!validApple(apple, "quickies_tip_2"));
  assert.ok(!validApple({...apple, revocationDate:1}, apple.productId));
  assert.ok(validPlay({purchaseState:0}, false));
  assert.ok(validPlay({purchaseState:0, purchaseType:0}, true));
  assert.ok(!validPlay({purchaseState:0}, true));
  assert.ok(!validPlay({purchaseState:0, purchaseType:0}, false));
  for (const purchaseState of [1,2]) assert.ok(!validPlay({purchaseState}, false));
  await assert.rejects(verifySupport({data:{platform:"ios",probe:true}}, null));
});
