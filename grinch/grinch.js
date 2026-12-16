// GovCloud logins that start on shared hosts, told apart by the gov client or directory in the URL.
const GOV_GOOGLE_CLIENT_IDS = [
  "887447947818-oeibak5kop4jh95bp61oe2ijem431m07.apps.googleusercontent.com", // vault.us1-build.fed.dog OIDC
];
const GOV_IDENTITY_STORES = [
  "d-98671fdc8b", // gov portal (us-gov-home.awsapps.com)
  "d-9067f50546", // gov-cml portal
];

const isHost = (url, host) => url.hostname === host || url.hostname.endsWith("." + host);

module.exports = {
  default: { name: "Google Chrome", profile: "datadoghq.com" },
  rules: [
    {
      match: [
        domain(
          "ddog-gov.com",
          "fed.dog",
          "amazonaws-us-gov.com",
          "us-gov-home.awsapps.com",
          "d-9067f50546.awsapps.com",
        ),
        // GovCloud regional AWS endpoints, e.g. the SSO OIDC authorize page oidc.us-gov-west-1.amazonaws.com.
        (url) => /(^|\.)us-gov-[a-z]+-\d\.amazonaws\.com$/.test(url.hostname),
        (url) =>
          url.hostname === "accounts.google.com" &&
          GOV_GOOGLE_CLIENT_IDS.includes(url.searchParams.get("client_id")),
        (url) =>
          isHost(url, "signin.aws") &&
          GOV_IDENTITY_STORES.includes(url.searchParams.get("identitystore_id")),
      ],
      open: { name: "Google Chrome", profile: "ddog-gov.com" },
    },
    {
      // Personal GitHub org/user (repos, PRs, issues); GitHub owner names are case-insensitive.
      match: (url) => url.hostname === "github.com" && /^\/lieseonlife(\/|$)/i.test(url.pathname),
      open: { name: "Google Chrome", profile: "Your Chrome" },
    },
  ],
};
