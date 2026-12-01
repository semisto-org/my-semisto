// Sentry est de la télémétrie OPTIONNELLE — jamais une dépendance dure du
// bootstrap. Il est servi depuis un CDN externe (jsdelivr, cf. importmap) et
// n'est utile que si un DSN est présent (`meta[name="sentry-dsn"]`).
//
// Bug Michael 2026-07-11 (menu mobile mort) : un `import` STATIQUE du CDN en tête
// de `application.js` faisait échouer TOUT le module d'entrée dès que jsdelivr
// était injoignable — protection anti-tracking d'iOS Safari, bloqueur de contenu,
// réseau. Résultat : `import "controllers"` ne s'exécutait jamais, Stimulus ne
// démarrait pas, et AUCUN élément interactif ne réagissait (le hamburger, premier
// touché sur mobile, « ne faisait rien »). En prod, aucun DSN n'est même
// configuré : on téléchargeait ce bundle au démarrage pour rien.
//
// Correctif : chargement DYNAMIQUE, gardé par la présence du DSN, avec échec
// avalé — la télémétrie est best-effort et ne peut plus casser le démarrage.
const dsn = document.querySelector('meta[name="sentry-dsn"]')?.content

if (dsn) {
  const environment = document.querySelector('meta[name="sentry-environment"]')?.content
  const release = document.querySelector('meta[name="sentry-release"]')?.content || undefined

  import("@sentry/browser")
    .then((Sentry) => Sentry.init({ dsn, environment, release }))
    .catch(() => {}) // CDN injoignable → on renonce à la télémétrie, l'app démarre.
}
