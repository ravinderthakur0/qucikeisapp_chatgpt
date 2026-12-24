const {createHash, X509Certificate} = require("node:crypto");

const productIds = new Set([2,5,10,25,50,100].map(n => "quickies_tip_" + n));
function validPlay(row, sandbox) {
  return row.purchaseState === 0 && (row.quantity ?? 1) === 1 &&
    (sandbox ? row.purchaseType === 0 : row.purchaseType == null);
}
function validApple(row, product) {
  return row.productId === product && row.type === "Consumable" &&
    row.transactionId && row.quantity === 1 && !row.revocationDate &&
    row.inAppOwnershipType === "PURCHASED";
}

// Only store a digest. Never log tokens, receipts or upstream response bodies.
async function verifySupport(request, db) {
  const env = process.env;
  const mode = env.QUICKIES_BILLING_MODE;
  const {platform, product, proof, probe} = request.data ?? {};
  const ios = platform === "ios";
  const allowed = ios ? env.QUICKIES_IOS_APP_ID : env.QUICKIES_ANDROID_APP_ID;
  const bundle = ios ? env.QUICKIES_APPLE_BUNDLE : env.QUICKIES_PLAY_PACKAGE;
  if (!["production", "sandbox"].includes(mode) || request.data.mode !== mode ||
      !["android", "ios"].includes(platform) || !allowed || request.app?.appId !== allowed ||
      !bundle || !/^[A-Za-z0-9_.-]+$/.test(bundle)) throw Error("Disabled");
  const sandbox = mode === "sandbox";
  if (!probe && (!productIds.has(product) || typeof proof !== "string" ||
      !proof.length || proof.length > 24000)) throw Error("Invalid");
  let id, consume;
  if (ios) {
    const {SignedDataVerifier, Environment} = require("@apple/app-store-server-library");
    const roots = env.QUICKIES_APPLE_ROOTS.split(",").map(s => new X509Certificate(Buffer.from(s, "base64")).raw);
    const appId = Number(env.QUICKIES_APPLE_NUMBER);
    if (!Number.isSafeInteger(appId) || appId <= 0) throw Error("Missing app ID");
    const verifier = new SignedDataVerifier(roots, true,
      sandbox ? Environment.SANDBOX : Environment.PRODUCTION, bundle, appId);
    if (probe === true) return {ready:true};
    const row = await verifier.verifyAndDecodeTransaction(proof);
    if (!validApple(row, product) || row.transactionId !== request.data.transaction) throw Error("Invalid transaction");
    id = row.transactionId;
  } else {
    const {GoogleAuth} = require("google-auth-library");
    const auth = new GoogleAuth({scopes:["https://www.googleapis.com/auth/androidpublisher"]});
    const token = await auth.getAccessToken();
    if (!token) throw Error("No access");
    if (probe === true) return {ready:true};
    if (!/^[a-zA-Z0-9._~-]{10,4096}$/.test(proof)) throw Error("Invalid token");
    const url = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/" +
      bundle + "/purchases/products/" + product + "/tokens/" + proof;
    const call = (suffix, method) => fetch(url + suffix, {
      method, headers:{Authorization:"Bearer " + token}, redirect:"error", signal:AbortSignal.timeout(8000)
    });
    const response = await call("", "GET");
    if (!response.ok) throw Error("Verification unavailable");
    const row = await response.json();
    if (!validPlay(row, sandbox)) throw Error("Not purchased");
    id = proof;
    if (row.consumptionState === 0) {
      consume = async () => {
        if (!(await call(":consume", "POST")).ok) throw Error("Consumption deferred");
      };
    } else if (row.consumptionState !== 1) throw Error("Unknown state");
  }
  const digest = createHash("sha256").update([mode,platform,bundle,id].join(":")).digest("hex");
  const receipt = db.collection("support_receipts").doc(digest);
  const complete = await db.runTransaction(async tx => {
    const prior = await tx.get(receipt);
    if (prior.exists) {
      if (prior.get("product") !== product) throw Error("Mismatch");
      return prior.get("complete");
    }
    if (!ios && !consume) throw Error("Previously consumed");
    tx.create(receipt, {mode, platform, product, createdAt:new Date(), complete:ios});
    return ios;
  });
  if (!complete) {
    if (consume) await consume();
    await receipt.update({complete:true});
  }
  return {verified:true};
}
module.exports = {verifySupport, validPlay, validApple};
