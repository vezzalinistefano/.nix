// n8n external hook (EXTERNAL_HOOK_FILES): no second login behind the reverse proxy.
//
// nginx lets a request through only after an Authelia login, then adds
// `Remote-User` and a secret header only it and n8n know. A request that
// carries both and has no valid n8n session gets one for the instance owner:
// a single-household instance, whoever passes Authelia runs it (as Grafana
// does with auth.proxy). The secret matters: other containers reach n8n on
// its podman networks without going through nginx, and must not be able to
// claim a user. Anything unexpected leaves n8n's own login form in place.
//
// It leans on n8n internals (AuthService, the Express stack), checked against
// n8n 3.5.8. After an n8n bump, open the site: if the login form is back, the
// log line "proxy-login:" says what moved. See docs/wiki/jupiter-n8n.md.
const crypto = require('crypto');

const N8N_DIR = process.env.N8N_PROXY_LOGIN_N8N_DIR || '/usr/local/lib/node_modules/n8n';
const SECRET = process.env.N8N_PROXY_LOGIN_SECRET || '';
const SECRET_HEADER = 'x-proxy-login-secret';
const USER_HEADER = 'remote-user';
const OWNER_ROLE = 'global:owner';
// A session found valid is not checked against the database again for this long
const VALID_FOR_MS = 60_000;

const log = (msg) => console.log(`proxy-login: ${msg}`);

const sameSecret = (got) => {
	if (typeof got !== 'string') return false;
	const a = Buffer.from(got);
	const b = Buffer.from(SECRET);
	return a.length === b.length && crypto.timingSafeEqual(a, b);
};

module.exports = {
	n8n: {
		ready: [
			async function (server) {
				try {
					if (SECRET.length < 32) {
						log('N8N_PROXY_LOGIN_SECRET is missing or short: not enabled');
						return;
					}
					const { Container } = require(require.resolve('@n8n/di', { paths: [N8N_DIR] }));
					const { AuthService } = require(`${N8N_DIR}/dist/auth/auth.service.js`);
					const { AUTH_COOKIE_NAME } = require(`${N8N_DIR}/dist/constants.js`);
					const auth = Container.get(AuthService);
					const users = this.dbCollections.User;

					const stack = server.app.router.stack;
					const cookies = stack.findIndex((layer) => layer.name === 'cookieParser');
					if (cookies < 0) {
						log('cookie parser not found in the Express stack: not enabled');
						return;
					}

					const valid = new Map(); // session token → when it was last found valid
					const isValid = async (token) => {
						const seen = valid.get(token);
						if (seen && Date.now() - seen < VALID_FOR_MS) return true;
						try {
							await auth.validateCookieToken(token);
						} catch {
							valid.delete(token);
							return false;
						}
						if (valid.size > 100) valid.clear();
						valid.set(token, Date.now());
						return true;
					};

					const proxyLogin = async (req, res, next) => {
						try {
							if (!sameSecret(req.headers[SECRET_HEADER]) || !req.headers[USER_HEADER]) return next();
							const token = req.cookies?.[AUTH_COOKIE_NAME];
							if (token && (await isValid(token))) return next();

							const owner = await users.findOne({
								where: { role: { slug: OWNER_ROLE } },
								relations: ['role'],
							});
							// No owner yet: n8n's first-start setup page comes first
							if (!owner?.email || owner.disabled) return next();

							// Authelia asked for the second factor, so the session counts as MFA
							auth.issueCookie(res, owner, true);
							// This very request is already signed in
							req.cookies = { ...req.cookies, [AUTH_COOKIE_NAME]: auth.issueJWT(owner, true) };
							log(`signed in ${owner.email} for ${req.headers[USER_HEADER]}`);
						} catch (error) {
							log(`left to n8n's own login: ${error?.message ?? error}`);
						}
						next();
					};

					// Right after the cookie parser, so before every route that checks the session
					server.app.use(proxyLogin);
					stack.splice(cookies + 1, 0, stack.pop());
					log('enabled');
				} catch (error) {
					log(`not enabled: ${error?.message ?? error}`);
				}
			},
		],
	},
};
