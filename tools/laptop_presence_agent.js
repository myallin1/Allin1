// Laptop presence heartbeat agent for Allin1 Admin -> Laptop Control.
// Writes hostname + lastSeen every 25s to `laptop_control/nizam_laptop`
// (matches admin_laptop_control_screen.dart's 90s staleness window).
// Uses GOOGLE_APPLICATION_CREDENTIALS or --firebase-cli-account (no secrets in repo).
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const admin = require('../functions/node_modules/firebase-admin');

const DEVICE_ID = 'nizam_laptop';
const HEARTBEAT_MS = 25_000;

function initCredential() {
  if (process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    if (!fs.existsSync(process.env.GOOGLE_APPLICATION_CREDENTIALS)) {
      throw new Error('The configured credential file does not exist.');
    }
    return admin.credential.applicationDefault();
  }
  if (!process.argv.includes('--firebase-cli-account')) {
    throw new Error('Use GOOGLE_APPLICATION_CREDENTIALS or --firebase-cli-account.');
  }
  const cliRoot = 'C:/Users/nijja/AppData/Roaming/npm/node_modules/firebase-tools/lib/';
  const auth = require(cliRoot + 'auth');
  const api = require(cliRoot + 'api');
  const account = auth.findAccountByEmail('nammaguruai@gmail.com');
  if (!account?.tokens?.refresh_token) {
    throw new Error('Sign in to Firebase CLI with the project account first.');
  }
  const privateDir = fs.mkdtempSync(path.join(os.tmpdir(), 'chitti-presence-adc-'));
  const privateFile = path.join(privateDir, 'adc.json');
  fs.writeFileSync(privateFile, JSON.stringify({
    type: 'authorized_user',
    client_id: api.clientId(),
    client_secret: api.clientSecret(),
    refresh_token: account.tokens.refresh_token,
  }), {mode: 0o600});
  process.env.GOOGLE_APPLICATION_CREDENTIALS = privateFile;
  process.on('exit', () => {
    try { fs.unlinkSync(privateFile); fs.rmdirSync(privateDir); } catch (_) {}
  });
  return admin.credential.applicationDefault();
}

async function beat(ref) {
  await ref.set({
    hostname: os.hostname(),
    platform: `${os.platform()} ${os.release()}`,
    lastSeen: admin.firestore.FieldValue.serverTimestamp(),
    agent: 'laptop_presence_agent.js',
  }, {merge: true});
}

async function main() {
  admin.initializeApp({credential: initCredential(), projectId: 'erode-super-app'});
  const db = admin.firestore();
  const ref = db.collection('laptop_control').doc(DEVICE_ID);

  await beat(ref);
  console.log(`[presence] Heartbeat sent for ${DEVICE_ID} (${os.hostname()})`);

  if (process.argv.includes('--once')) {
    process.exit(0);
  }

  setInterval(() => {
    beat(ref).catch((err) => {
      console.error('[presence] Heartbeat failed:', err.message || err);
    });
  }, HEARTBEAT_MS);
}

main().catch((err) => {
  console.error('[presence] Fatal:', err.message || err);
  process.exit(1);
});
