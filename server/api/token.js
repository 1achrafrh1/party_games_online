// Issues a LiveKit token only to the host or an accepted member of an online room.
import { SignJWT, createRemoteJWKSet, jwtVerify } from 'jose';

const PROJECT = 'myapp1-21dbe';
const DB = 'https://myapp1-21dbe-default-rtdb.firebaseio.com';
const keys = createRemoteJWKSet(
  new URL('https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'),
);

export default async function handler(req, res) {
  res.setHeader('cache-control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: 'method' });
  const { LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET } = process.env;
  if (!LIVEKIT_URL || !LIVEKIT_API_KEY || !LIVEKIT_API_SECRET) return res.status(500).json({ error: 'env' });

  try {
    const { idToken, code, name } = req.body ?? {};
    if (typeof idToken !== 'string' || !/^[a-z0-9]{6}$/.test(code ?? '')) return res.status(400).json({ error: 'input' });

    const { payload } = await jwtVerify(idToken, keys, {
      issuer: `https://securetoken.google.com/${PROJECT}`,
      audience: PROJECT,
      algorithms: ['RS256'],
    });
    const uid = payload.sub;

    // Read with the user's own token, so the database rules apply.
    const read = async (path) => {
      const r = await fetch(`${DB}/rooms/${code}/${path}.json?auth=${encodeURIComponent(idToken)}`);
      return r.ok ? r.json() : null;
    };
    if ((await read('meta/host')) !== uid && (await read(`allowed/${uid}`)) !== true) {
      return res.status(403).json({ error: 'not a member' });
    }

    const token = await new SignJWT({
      name: String(name ?? '').slice(0, 30),
      video: { room: `pg-${code}`, roomJoin: true, canPublish: true, canSubscribe: true, canPublishData: false, canPublishSources: ['microphone'] },
    })
      .setProtectedHeader({ alg: 'HS256', typ: 'JWT' })
      .setIssuer(LIVEKIT_API_KEY)
      .setSubject(uid)
      .setNotBefore('0s')
      .setExpirationTime('6h')
      .sign(new TextEncoder().encode(LIVEKIT_API_SECRET));

    return res.status(200).json({ url: LIVEKIT_URL, token });
  } catch {
    return res.status(401).json({ error: 'unauthorized' });
  }
}
