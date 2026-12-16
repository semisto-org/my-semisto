require "test_helper"
require_relative "support/chrome_storage_reset"

# System tests (Capybara + Selenium headless Chrome) — vérif UI mandatée par le
# projet (Playwright/Capybara, PAS Interceptor). Sert aussi à capturer les
# screenshots joints aux PR (desktop + mobile) via `page.save_screenshot`.
#
# ── #1042 — LE REGISTRE DES ROUGES, ET LA CAUSE DE CHACUN ────────────────────
#
# La porte s'était mise à mentir : d'une passe à l'autre, sur la MÊME `main`,
# des ensembles d'échecs disjoints. Mesuré le 2026-09-02, trois passes de la
# suite complète sous verrou, sans un seul commit d'agent : 3 rouges, puis 6,
# puis 7 — douze bancs distincts, deux seulement communs aux trois.
#
# Le registre ci-dessous est celui de la MESURE, pas celui de la rumeur. Chaque
# ligne porte sa cause ; le détail est écrit dans le banc concerné.
#
# VRAIS DÉFAUTS, posés sur `main` le jour même — c'est eux que le bruit cachait
#   app_switcher              3dbcbaae avait retiré la réserve d'icône du
#                             sélecteur, le banc la lisait encore. Devenu la
#                             garde inverse que le message de ce commit
#                             annonçait sans l'avoir écrite.
#   boosts_parity             38c87434 avait fait tutoyer le titre de la page ;
#                             le banc recopiait l'ancienne chaîne en dur.
#
# DÉPENDANCE À L'ORDRE — la famille la plus large, et la plus trompeuse
#   administratio_finances, administratio_structures, administratio_revenues,
#   timesheet_kilometers, todo_title_edit, search_facets
#                             `session[:hub_id]` survit d'un test à l'autre
#                             quand la remise à zéro de Capybara échoue en
#                             silence ; la connexion atterrit sur l'autre hub et
#                             l'écran répond « Tu n'as pas accès à cette
#                             application » — ou le contrôleur lève
#                             `RecordNotFound` sur un `WHERE hub_id = $1`.
#                             Six captures d'échec, six écrans différents, la
#                             même signature. Réglé dans `sign_in_as`.
#
# LECTURE INSTANTANÉE D'UN EFFET ASYNCHRONE
#   feedback_launcher (#999)  [open] tombe en synchrone, l'événement `close` qui
#                             vide l'iframe est mis en file. #999 la disait
#                             déterministe ; la mesure dit course.
#   modal_transition          la même, sur `.is-closing`.
#
# ATTENTE MANQUANTE, OU POSÉE SUR LE MAUVAIS NŒUD
#   lexxy_migration           on attendait l'enveloppe `lexxy-editor`, le script
#                             saisissait son `[contenteditable]` interne.
#   app_switcher              un script JS lisait trois nœuds, un seul attendu.
#   project_schedule_parity   l'oracle était posé sur la matérialisation de la
#                             série alors que c'est le `select` de récurrence
#                             qui n'avait pas pris.
#
# COURSE DE GÉNÉRATION D'APERÇU (ActiveStorage, cf. `precuire_apercu!`)
#   vault_thumbnails, upload_page_navigation
#
# GESTE PERDU SOUS CHARGE — la parade du banc, appliquée là où elle manquait
#   ping_composer             clic synthétique perdu → `js_click`.
#   meeting_notes             frappe clavier perdue → `frapper_dans_lediteur!`.
#
# SEUIL D'ABANDON — le fond du bruit
#   administratio_finances, todo_groups_shot, vault_toolbar, meeting_link,
#   notifications_sidebar_parity, conceptio_background_orientation
#                             Capybara abandonnait après DEUX secondes.
#
# Les dix noms que l'issue #1042 tenait de rapports d'agents — `modal_transition`,
# `lightbox`, `project_rename`, `chat_boost`, `conceptio_presence`, `people_field`,
# `notifications_sidebar_parity`, `comment_gestures`, `conceptio_lifecycle` — sont
# restés VERTS aux trois passes de référence ; deux d'entre eux ont rougi plus
# tard, sous une charge de 42. Leur silence n'innocente rien : il dit seulement
# que la charge de ce jour-là ne les avait pas encore atteints.
#
# CAUSE ENCORE INCONNUE — marquée dans le code, jamais éteinte
#   notifications_sidebar_parity ("tout marquer lu")
#                             2 rouges sur 12 passes complètes, jamais rejoué
#                             seul. Le seuil, la garde de #915, le hub par
#                             cookie et les bases de worker sont écartés, chacun
#                             par une mesure. Ce qui a été essayé et ce qu'il
#                             reste à instrumenter sont écrits DANS le banc.
#
# ── #1094 — CE QUE LA NUIT DU 05→06/09 A MESURÉ : LE NOYAU EXISTE ────────────
#
# Le titre de l'issue dit « aucun reproductible ». La mesure dit le contraire, et
# c'est le fait qui compte : neuf agents ont rejoué le banc en parallèle sur ce
# dépôt, dont au moins quatre avec une contre-épreuve sur `main` NU (572bc13e).
# Un même lot est ressorti à chaque fois, sans une ligne ajoutée —
# `chat_send_button`, `ping_composer`, `docs_files_parity`, `lexxy_migration`,
# `timesheet_tray`. À côté, un halo variable (`administratio_finances`,
# `agenda_odj`, `my_bar_trays`, `meeting_mode`, `meeting_minutes`) qui suit la
# charge : 8 à 10 rouges à charge 90-120, 2 ou 3 machine au repos.
#
# DEUX POPULATIONS, ET IL FAUT LES SÉPARER POUR NE PAS PERDRE SON TEMPS :
#   * un ARTEFACT DE CHARGE se déplace d'une passe à l'autre et disparaît au
#     repos ; son remède est le verrou et le seuil partagé, tous deux déjà posés.
#   * un DÉFAUT DE BANC revient au même endroit, et la charge ne fait que le
#     rendre plus fréquent. C'est celui-là qui « tourne » en apparence, parce
#     qu'il est noyé une fois sur deux dans le halo.
#
# LES CAUSES DU NOYAU. Quatre sont REPRODUITES ici — trois au relevé de départ
# (cinq bancs joués ensemble le 2026-09-06 sous verrou, charge 107-173 : 26 runs,
# 3 rouges) et une quatrième trouvée par la triple passe de vérification, à la
# charge la PLUS BASSE de la nuit. Deux sont établies par SONDE, c'est-à-dire par
# une mesure directe au navigateur de ce que le banc suppose. La distinction est
# dite ligne par ligne, parce qu'un rouge reproduit et une cause démontrée ne
# pèsent pas pareil.
#
# APRÈS #1094 : trois passes consécutives des six bancs guéris, 31 runs chacune,
# 0 échec 0 erreur, à des charges de 104, 158 et 235 (2026-09-06). La machine
# n'est jamais descendue sous 86 cette nuit-là — le « au repos » du critère
# d'origine n'a pas pu être obtenu, et ces trois passes sont plus dures que lui.
#
#   [sonde]  chat_send_button, ping_composer   Attente posée sur `<lexxy-editor>`, pilotage
#                                              de son `[contenteditable]`, qui n'existe
#                                              qu'après l'upgrade du custom element. Même
#                                              défaut que celui réparé DANS `lexxy_migration`
#                                              par #1042, jamais partagé. → `editeur_pret!`.
#   [sonde]  chat_send_button                  `assert find("[data-testid=ping-send]").disabled?`
#                                              lit le DOM UNE FOIS. Or le serveur rend le
#                                              bouton SANS `disabled` (vérifié : l'attribut
#                                              n'est nulle part dans la vue) ; c'est Stimulus
#                                              qui le pose au `connect`. Le banc mesurait donc
#                                              la vitesse de démarrage du JS. → `assert_selector`.
#   [rouge]  timesheet_tray (×2)               `teinte_posee` rendait DEUX LECTURES IDENTIQUES
#                                              comme preuve d'arrivée. L'état de départ est
#                                              stable lui aussi : relevé « Expected [27,23,18],
#                                              Actual [0,0,0] », soit le fond transparent
#                                              d'avant le clic. → `couleur_posee!`, oracle positif.
#   [rouge]  timesheet_tray                    `find("body").send_keys(:escape)` : touche
#                                              perdue, panneau resté ouvert, `closeOnEsc`
#                                              accusé à tort. → `frapper_touche!`.
#   [rouge]  lexxy_migration                   Le COLLAGE fabriqué se perd comme le clic et
#                                              la frappe : 1 passe rouge sur 3 (charge 86,
#                                              2026-09-06), « expected to find css
#                                              lexxy-editor h2 » avec le `[contenteditable]`
#                                              pourtant présent. L'événement `paste` part
#                                              avant que Lexical n'ait branché son écoute.
#                                              → `rejouer_le_geste!`.
#   [rouge]  docs_files_parity                 `assert_button "🙌"` : le bouton figé a été
#                                              RETIRÉ par #1034 (ISC-887, b58a5b0b) au profit
#                                              de la barre partagée. Ce rouge-là n'a rien
#                                              d'intermittent — il est déterministe depuis ce
#                                              commit, et c'est la famille `boosts_parity` du
#                                              registre ci-dessus, à l'identique.
#
# LA LEÇON, ET ELLE EST STRUCTURELLE : sur cinq bancs, quatre portaient une
# parade que le dépôt possédait déjà, réparée ailleurs et jamais partagée. Un
# remède écrit dans UN banc n'est pas un remède du dépôt. C'est pourquoi les
# parades de #1094 sont toutes ici, et aucune dans un fichier de test.
#
# UN COUPLAGE QUI EXISTE, LUI, ET QUI N'EST PAS DANS LE BANC : DEUX SUITES DANS
# LE MÊME RÉPERTOIRE. Mesuré à mes dépens le 2026-09-06 — un `bin/rails test`
# (suite unitaire, 4 workers) lancé pendant un `bin/system-tests` dans le MÊME
# répertoire de travail a rendu 26 erreurs, toutes `PG::TRDeadlockDetected` sur
# `active_record/test_databases.rb:26 create_and_load_schema`. La cause est
# mécanique : le nom de base se dérive du CHEMIN du dépôt (#968), donc les deux
# suites visent les mêmes `…_0`, `…_1`, `…_2`, et chacune les recrée au fork.
# La dérivation par répertoire protège d'un AUTRE répertoire, pas de soi-même ;
# et le verrou de `bin/system-tests` ne couvre pas la suite unitaire, qui n'en
# prend aucun. C'est un bruit qui ressemble trait pour trait à une « instabilité
# de charge » — sauf qu'il n'a rien d'aléatoire. Règle : une seule suite à la
# fois par répertoire de travail, quelle que soit sa nature.
#
# LE COUPLAGE GLOBAL, CHERCHÉ ET NON TROUVÉ ICI. #1083 a montré que
# `parallelize` écrit une GLOBALE Minitest (`Minitest.parallel_executor`,
# activesupport-8.1.3.1 `test_case.rb:125`), si bien qu'un `parallelize(workers: 1)`
# posé dans un seul fichier s'impose à tout le run. Deux fichiers du dépôt en
# portent un (`test/integration/sentry_integration_test.rb`,
# `test/lib/sentry_scrubber_test.rb`). Le banc SYSTÈME y échappe pour deux
# raisons indépendantes, et il fallait le vérifier plutôt que le supposer :
# `bin/rails test:system` ne charge que `test/system/`, donc ces deux fichiers
# ne sont jamais lus ; et `bin/system-tests` exporte `PARALLEL_WORKERS=3`, que
# `parallelize` lit EN PRIORITÉ sur son argument (`test_case.rb:115-116`) —
# quel que soit le dernier appel à écrire la globale, le banc tourne à 3.
# Le sujet reste entier pour la suite UNITAIRE : c'est #1083, pas #1094.
#
# CE QUI RESTE, COMPTÉ ET NON DEVINÉ (`test/system/`, 212 fichiers, 2026-09-06,
# après les corrections de #1094). L'issue demandait l'inventaire pour que la
# suite soit bornée ; le voici, avec sa lecture :
#
#   181  `find(…).click`            à convertir au cas par cas (184 avant). TOUS
#                                   ne sont pas des déclencheurs : `js_click` ne
#                                   se justifie que sur ce qui OUVRE, BASCULE ou
#                                   SOUMET.
#    56  `click_on/_button/_link`   (61 avant) même arbitrage ; `js_click` prend
#                                   désormais les arguments de `find`, donc
#                                   `js_click(:button, "Créer")` est possible partout.
#    51  `send_keys`                (54 avant) dont une partie est le SUJET du test
#                                   (un raccourci se teste au clavier) : ceux-là
#                                   vont à `frapper_touche!`, pas à une injection JS.
#    57  `fill_in`                  (61 avant) → `js_fill` là où la frappe n'est
#                                   pas le sujet.
#    65  `wait: <chiffre>`          (70 avant) dont 45 × `wait: 10`, soit la MOITIÉ
#                                   du seuil partagé — un seuil recopié est un seuil
#                                   qui diverge (CLAUDE.md l'écrit). Les 17 `wait: 0|1`
#                                   sont délibérés : ce sont des sondes qui ne
#                                   doivent PAS attendre.
#    26  `sleep`                    (32 avant) dont une vingtaine sont des pas de
#                                   sondage dans une boucle bornée (légitimes) ;
#                                   les autres sont des paris sur la vitesse.
#   214  `js_click`                 (202 avant) — la parade, là où elle est posée.
#
# CE N'EST PAS FAIT ICI, ET C'EST DÉLIBÉRÉ : une substitution en masse sur
# vingt-cinq fichiers ne peut pas être prouvée dans la même nuit, et un remède
# non prouvé sur un instrument de mesure est exactement ce que cette issue
# reproche au banc. Les six fichiers du lot reproductible sont traités à fond ;
# le reste attend sa propre mesure.
#
# APRÈS : trois passes consécutives du code livré, 487 tests, 0 échec 0 erreur,
# en 325 / 304 / 311 s (2026-09-02, charge 5 à 12) ; puis, après fusion de
# `main` (497 tests), 0 / 0 / 1 en 305 / 301 / 305 s — le rouge restant étant
# celui ci-dessus.
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # ── PARALLÉLISME : plafonné À 3, et ce n'est pas un réglage de confort ─────────
  # `test_helper.rb` déclare `parallelize(workers: :number_of_processors)` pour
  # TOUT le banc. Pour les tests unitaires c'est gratuit. Ici, chaque worker
  # démarre EN PLUS son propre chromedriver et sa propre instance Chrome
  # headless — sur ce Mac, 10 workers font une trentaine de processus lourds
  # lancés d'un coup.
  #
  # Mesuré le 2026-08-21, et ce n'est pas une estimation : le run par défaut a
  # poussé le load average à 97 et rempli le swap à 15,4 Go sur 16, sur une
  # machine qui faisait déjà tourner des sessions d'agent, leurs serveurs MCP et
  # deux Chrome. Plus un octet allouable — Activity Monitor lui-même ne se
  # lançait plus. Il a fallu tuer l'arbre entier à la main.
  #
  # Le banc système tourne sur le POSTE DE TRAVAIL de Michael, pas sur un runner
  # CI jetable : la ressource rare n'est pas le temps CPU, c'est la RAM que les
  # autres programmes ont encore le droit d'utiliser pendant le run. Un banc deux
  # fois plus lent qui laisse la machine vivante bat un banc rapide qui la fige.
  #
  # NE PAS remonter ce chiffre en pensant gagner du temps. Le besoin d'un
  # parallélisme plus large se discute avec Michael d'abord ; en attendant, la
  # porte de sortie est explicite et ponctuelle :
  #   SYSTEM_TEST_WORKERS=1 bin/rails test:system   # débogage, sortie lisible
  parallelize(workers: Integer(ENV.fetch("SYSTEM_TEST_WORKERS", 3)))

  # ── ORPHELINS : faire tourner `at_exit` quand le run est INTERROMPU ───────────
  # Selenium arrête son chromedriver par un `at_exit` (`ServiceManager#start` →
  # `Platform.exit_hook`, selenium-webdriver 4.46 `platform.rb:150`) — et
  # `at_exit` ne tourne PAS quand le processus reçoit SIGTERM. Un run coupé de
  # l'extérieur laissait donc un chromedriver et son Chrome par worker, vivants,
  # à consommer la RAM qu'on cherchait précisément à récupérer : constaté le
  # 2026-08-21, dix drivers survivants qu'il a fallu finir au `kill -9`.
  #
  # On traduit donc le signal en sortie ORDONNÉE : `exit` lève `SystemExit`,
  # ce qui déroule les `at_exit` — dont celui de Selenium, qui arrête le driver,
  # qui arrête son Chrome. `exit!` ne le ferait pas, c'est tout l'inverse de ce
  # qu'on veut ici.
  #
  # Les traps sont posés à la CHARGE de cette classe, donc avant que
  # `parallelize` ne forke : chaque worker en hérite, et chacun nettoie le driver
  # qu'il a lui-même démarré (le `exit_hook` de Selenium est gardé par
  # `Process.pid == pid`, il ne fait rien dans un autre processus).
  #
  # SIGKILL reste hors de portée — aucun code ne tourne après, par définition.
  %w[TERM INT].each do |signal|
    Signal.trap(signal) { exit(1) }
  end

  # ── #919 — LE SEUIL D'ABANDON D'UNE ATTENTE SONDÉE ───────────────────────────
  #
  # Neuf fichiers de `test/system/` portaient le même helper d'attente recopié
  # sous quatre noms — `wait_until`, `wait_for_stimulus`, `wait_for_dialog_focus`,
  # `assert_eventually` — chacun avec un délai EN DUR de 5 secondes. Douze sites.
  #
  # Ces helpers ne DORMENT pas : ils sondent une condition et reviennent dès
  # qu'elle est vraie. Leur délai n'est donc pas une durée d'attente mais un
  # SEUIL D'ABANDON — et l'allonger ne coûte rien quand tout va bien. Sous trois
  # workers, chacun avec son chromedriver et son Chrome, un aller-retour serveur
  # dépasse régulièrement cinq secondes : le test abandonnait avant que la
  # condition n'arrive.
  #
  # C'est la cause mesurée des rouges intermittents du 2026-08-25 — cinq bancs
  # complets, des fichiers différents à chaque fois, tous verts en isolé.
  #
  # Ce que ce réglage NE fait PAS : masquer un défaut. Si la condition n'arrive
  # jamais, le test rougit toujours — simplement plus tard. Et il ne ralentit pas
  # la suite : une sonde qui aboutit en 200 ms sort en 200 ms, quel que soit le
  # seuil. Le seul cas où l'on paie ces secondes est celui d'un test qui allait
  # échouer de toute façon.
  #
  # NE PAS transformer en `sleep` : on attend un SIGNAL, pas une durée.
  ATTENTE_SERVEUR = Float(ENV.fetch("SYSTEM_TEST_WAIT", 20)).freeze

  # ── #1042 — LE MÊME SEUIL POUR CAPYBARA LUI-MÊME ─────────────────────────────
  #
  # #919 avait relevé le seuil des helpers MAISON à 20 s. Il avait laissé
  # intact celui de Capybara : `default_max_wait_time` vaut **2 secondes** par
  # défaut (capybara.rb), et c'est ce chiffre-là qui gouvernait la très grande
  # majorité des assertions du banc — toutes celles écrites sans `wait:`.
  #
  # Deux secondes pour un aller-retour serveur + rendu Turbo, sur une machine qui
  # fait tourner trois Chrome headless (et souvent ceux d'une autre session
  # d'agent à côté) : la porte rendait un verdict sur la vitesse de la machine,
  # pas sur le code.
  #
  # Mesuré le 2026-09-02 (issue #1042), trois passes de la suite complète sur
  # `main` nue, sous verrou : 3 rouges, puis 6, puis 7 — douze bancs distincts,
  # deux seulement communs aux trois passes. Le motif dominant des relevés est
  # littéralement celui-ci : « expected to find css … but there were no matches »
  # sur des écrans qui s'affichent parfaitement quand on les regarde.
  #
  # Ce que ce réglage NE fait PAS, et c'est ce qui le rend sûr : il n'ajoute
  # AUCUNE seconde à un test qui passe. Une assertion positive sort dès que la
  # condition est vraie ; une assertion négative (`assert_no_selector`) sort dès
  # que l'élément est absent. Le seuil n'est payé que par un test qui allait
  # échouer de toute façon — il échoue simplement plus tard, et pour la bonne
  # raison.
  #
  # Les 251 `wait: 2|3|5` écrits en dur dans `test/system/` ont été ramenés au
  # même seuil par la même passe : un seuil recopié en dur est un seuil qui
  # diverge, et c'est déjà la leçon de #919.
  Capybara.default_max_wait_time = ATTENTE_SERVEUR

  # La même attente, quand on connaît la VALEUR attendue. Écrite ici et pas dans
  # cinq fichiers : elle y était recopiée à l'identique (mesuré — cinq copies,
  # une seule variante), et cinq copies d'un helper d'attente finissent toujours
  # par diverger sur le seuil ou sur le pas.
  def assert_eventually(expected, timeout: ATTENTE_SERVEUR)
    lu = nil
    attendre_en_base!("attendu #{expected.inspect}, jamais atteint", timeout: timeout) do
      lu = yield
      lu == expected
    end
    assert_equal expected, lu
  rescue Minitest::Assertion
    assert_equal expected, lu # rejoue l'échec avec le diff lisible de Minitest
  end

  # ── #1231 — « LE CONTRÔLEUR EST-IL BRANCHÉ ? », ÉCRIT UNE FOIS ───────────────
  #
  # Les contrôleurs Stimulus se chargent en eager ASYNCHRONE : cliquer un
  # déclencheur avant que son contrôleur ne soit connecté, c'est cliquer dans le
  # vide — l'action `data-action` n'est pas encore branchée, et le clic est
  # perdu sans que rien ne le dise. D'où cette garde, qui était recopiée dans
  # QUATORZE bancs de `test/system/` (mesuré le 2026-09-15 : treize corps
  # identiques au caractère près, plus un quatorzième sous le nom
  # `attendre_stimulus!`). `calendar_polish_screens_test` garde volontairement sa
  # variante locale — elle REND `false` au lieu de lever, et ce banc de captures
  # s'en sert pour passer son chemin.
  #
  # `scope:` N'EST PAS UN ORNEMENT — sans lui la garde peut ne rien prouver.
  # La version recopiée interrogeait `document.querySelector('[data-controller~=…]')`,
  # c'est-à-dire le PREMIER élément du document qui porte cet identifiant, jamais
  # celui qu'on s'apprête à cliquer. Sur une page de réunion, le premier
  # `[data-controller~="modal"]` est le lanceur de feedback de l'en-tête
  # (`shared/_feedback_launcher`), connecté depuis le chargement de la page :
  # la garde répondait « oui » instantanément et ne disait rien du bandeau visé
  # (relevé de la sonde #1231 : `modaux[0] = feedback-launcher-root`,
  # `premier_est_le_bandeau: false`). Passer `scope:` vise l'élément réel.
  #
  # Ce n'est pas un `sleep` : on sonde une condition et on sort dès qu'elle est
  # vraie. `timeout` est un SEUIL D'ABANDON, et c'est celui du dépôt.
  def wait_for_stimulus(identifier, scope: nil, timeout: ATTENTE_SERVEUR)
    selecteur = scope || "[data-controller~=\"#{identifier}\"]"
    deadline = Time.now + timeout
    script = "!!(window.Stimulus && document.querySelector('#{selecteur}') && " \
             "window.Stimulus.getControllerForElementAndIdentifier(document.querySelector('#{selecteur}'), '#{identifier}'))"
    until page.evaluate_script(script)
      raise "contrôleur Stimulus « #{identifier} » jamais connecté sur #{selecteur}" if Time.now > deadline
      sleep 0.1
    end
  end

  # Cliquer un élément d'une liste QUI SE RE-REND sous les doigts.
  #
  # #919 — attendre que la liste soit filtrée ne suffit pas : entre l'attente et
  # le clic, `find` refait une requête, et le nœud qu'il rend peut être remplacé
  # avant que le clic parte. Selenium lève alors `ElementNotInteractableError`
  # (ou `StaleElementReference`) — deux symptômes du même instant.
  #
  # On ne dort pas : on RÉESSAIE le couple find+clic tant qu'il échoue pour cette
  # raison précise, borné par le seuil partagé. Toute autre erreur remonte telle
  # quelle — un sélecteur faux doit rester un sélecteur faux.
  VOLATILES = [ Selenium::WebDriver::Error::ElementNotInteractableError,
                Selenium::WebDriver::Error::StaleElementReferenceError ].freeze

  # #1344 — LA SIGNATURE EST CELLE DE `find`, comme pour `js_click` (#1094), et
  # pour une raison mesurée : viser par le SEUL sélecteur CSS ne suffit pas
  # quand la liste se REMPLIT à nouveau. Le banc `people_field_test` attend
  # « exactement une option nommée Zoé », puis clique — et entre les deux le
  # champ peut perdre le focus, le filtre se vider et les quatre options
  # revenir. `find` rend alors `Capybara::Ambiguous`, qui n'est PAS une erreur
  # volatile : c'est un sélecteur devenu faux. Viser par le texte le garde vrai
  # des deux côtés du re-rendu, et l'ambiguïté reste ce qu'elle doit être — une
  # erreur.
  def cliquer_volatil!(*args, timeout: ATTENTE_SERVEUR, **options)
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    begin
      find(*args, **options).click
    rescue *VOLATILES => e
      raise e if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
      sleep 0.05
      retry
    end
  end

  # ── #1366 — UNE FRAME QUI « AVANCE » FINIT DE NAVIGUER BIEN APRÈS AVOIR
  #           AFFICHÉ SON CONTENU, ET CE QU'ON LANCE ENTRE LES DEUX EST ANNULÉ ─
  #
  # `ContactoContactsTableTest` était rouge au banc complet — trois passages, la
  # même ligne, le même message : filtrer la liste, cliquer « Réinitialiser », et
  # la liste restait filtrée. Le clic n'était pas perdu par le navigateur, ni
  # avalé par la charge. Il était ANNULÉ par Turbo, et la mesure le dit à la
  # milliseconde.
  #
  # ET IL N'EST PAS DÉPENDANT DE L'ORDRE, malgré les apparences : #1366 le
  # décrivait « vert joué seul », il est rouge 3 fois sur 3 joué seul, à un seul
  # worker, sur un `main` propre. Le voisin qu'on cherchait n'existe pas — la
  # course est ENTIÈRE dans ce test, et ce qui la décide est la vitesse à
  # laquelle Chrome repeint, pas l'ordre du banc.
  #
  # Une `turbo-frame` qui navigue avec `data-turbo-action="advance"` fait ceci,
  # dans cet ordre (turbo-rails 2.0.23, `FrameController#loadFrameResponse`) :
  #
  #   changeHistory()            l'URL avance — AVANT le rendu
  #   await view.render(...)     le contenu de la frame est échangé
  #   this.complete = true       l'attribut `complete` apparaît sur la frame
  #   frameRendered / frameLoaded
  #   await fetchResponseLoaded  → session.visit(frame.src) : SA visite Drive
  #
  # Or `Navigator#startVisit` commence par `stop()`, qui ANNULE la visite en
  # cours. Une navigation pleine page lancée avant la dernière ligne EST la
  # visite en cours : elle disparaît, et la page reste sur l'URL de la frame.
  # Mouchard posé sur les évènements Turbo, Chrome headless, 2026-09-21 :
  #
  #    60 ms  l'URL a déjà avancé, puis turbo:before-frame-render
  #   124 ms  la frame tient 1 ligne — l'oracle de CONTENU est vrai, le test part
  #   250 ms  complete=true, puis turbo:frame-render / turbo:frame-load
  #   253 ms  turbo:visit vers l'URL FILTRÉE — tout clic parti avant est annulé
  #   420 ms  turbo:load : la navigation de la frame est enfin terminée
  #
  # LA FENÊTRE FAIT 129 ms, et elle s'ouvre exactement là où le test croyait que
  # tout était fini. Chrome headless étale ses repaints, trois workers l'étalent
  # encore : c'est pour ça que le banc complet le voyait rouge à tous les coups
  # et qu'un rejeu isolé sur machine calme pouvait passer.
  #
  # NI L'URL NI LE CONTENU NE SONT DES ORACLES : tous deux sont vrais AVANT la
  # visite qui annule. `complete` l'est — Turbo le pose lui-même, une fois, quand
  # la frame a fini, et la visite différée ne l'efface pas (vérifié à t+3 s).
  #
  # CE N'EST PAS UN DÉFAUT DU SEUL BANC : un humain qui clique dans cette même
  # fenêtre voit son clic avalé de la même façon, et la vue affirme pourtant que
  # ce lien est « toujours fiable ». Comme la course d'aperçu de #1042 plus bas,
  # cela mérite son issue à part — ici on répare l'instrument de mesure, pas le
  # produit.
  #
  # CE QUI RESTE, ET QU'IL FAUT DIRE : entre `complete` et la visite différée il
  # subsiste 3 ms mesurées. Capybara ne peut pas viser ce trou — il lui faut au
  # moins deux allers-retours CDP (voir `complete`, puis trouver et cliquer),
  # soit un ordre de grandeur de plus. La seconde attente ci-dessous ferme le cas
  # courant pour de bon : quand la visite différée est déjà en vol, `aria-busy`
  # est posé sur `<html>` (`Session#visitStarted`) et retiré à la fin
  # (`visitCompleted`), et on attend donc sa fin réelle. Ce n'est ni un `sleep`
  # ni un seuil allongé : les deux assertions sortent dès que leur condition est
  # vraie, sous le seuil partagé `ATTENTE_SERVEUR`.
  def frame_a_fini_de_naviguer!(id, timeout: ATTENTE_SERVEUR)
    assert_selector "turbo-frame##{id}[complete]", visible: :all, wait: timeout
    assert_no_selector "html[aria-busy]", visible: :all, wait: timeout
  end

  # Attendre qu'une ÉCRITURE ait atterri, quand le DOM ne sait pas le dire.
  #
  # #919 interdit les `sleep` — et a raison : dormir une durée fixe, c'est parier
  # sur la vitesse de la machine. Mais tout n'a pas de signal DOM. Un autosave
  # par `fetch` qui ne fait que basculer un libellé (« Enregistré » ↔ « … », et
  # « Enregistré » est AUSSI l'état initial) ne laisse rien à attendre à l'écran :
  # la base est alors le seul oracle honnête.
  #
  # Ce helper attend donc une CONDITION, pas une durée — c'est la différence.
  # Bornée par le même seuil que les attentes Capybara, il suit la machine au
  # lieu de figer un chiffre trouvé un jour de calme (le cas d'origine scrutait
  # 2 s en dur, et rougissait sous charge).
  def attendre_en_base!(message = "l'écriture n'a pas atterri", timeout: ATTENTE_SERVEUR)
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    loop do
      valeur = yield
      return valeur if valeur
      flunk(message) if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
      sleep 0.05
    end
  end

  # ── #1042 — PRÉ-CUIRE L'APERÇU D'UN PDF AVANT DE L'AFFICHER ─────────────────
  #
  # CAUSE NOMMÉE : course de génération d'aperçu dans ActiveStorage. Un écran qui
  # montre la vignette d'un PDF demande une URL de représentation ; si DEUX
  # requêtes pour le même blob se croisent (le navigateur en émet volontiers
  # deux : liste puis lightbox, ou re-demande après un redimensionnement), les
  # deux voient `processed?` faux et lancent chacune `process`. La seconde
  # attache un `preview_image` qui PURGE celui de la première ; l'instance de la
  # première a alors une pièce jointe détruite, `image.variant(…)` rend `nil`
  # (`delegate_missing_to :attachment, allow_nil: true`) et Rails lève
  # « undefined method 'processed' for nil » dans le serveur.
  #
  # Relevé le 2026-09-02, passe 3 de référence, sur `vault_thumbnails` ET
  # `upload_page_navigation` — les deux bancs qui affichent le PDF de fixture.
  # La charge ne crée pas la course, elle l'écarte assez pour qu'elle se voie.
  #
  # CE N'EST PAS UN DÉFAUT DU BANC : la même course existe en production, où
  # Puma sert plusieurs requêtes en parallèle. Elle mérite son issue à part —
  # elle n'est pas du ressort de #1042, qui répare l'instrument de mesure et non
  # le produit. Ici on cuit donc l'aperçu UNE FOIS, hors navigateur, à la
  # fabrication de la fixture : la vignette servie ensuite est la même, mais
  # aucune requête n'a plus à la générer, donc plus rien à se disputer.
  #
  # `preview({})` sans transformation ne fabrique QUE l'image d'aperçu
  # (`variant?` est faux) : on ne pré-cuit pas une variante dont personne ne veut.
  def precuire_apercu!(fichier)
    fichier.preview({}).processed if fichier.attached? && fichier.previewable?
  end

  DESKTOP = [ 1440, 900 ].freeze

  # ── #1215 — 390, ET PLUS 414 ────────────────────────────────────────────────
  #
  # `MOBILE` valait `414 × 896` (iPhone 8 Plus / XR, 2017). Plus aucun téléphone
  # de référence ne fait 414 px : depuis l'iPhone 12 (2020) et jusqu'aux modèles
  # courants, la largeur CSS est 390. Les issues récentes demandaient toutes 390
  # et les bancs l'écrivaient à la main à côté de `MOBILE` (`interface_switcher`,
  # `meeting_ended_notice`, `registration_contact_edit`, `builder_capture`…) —
  # deux références coexistaient, celle du helper n'étant plus la bonne. #1215
  # tranche pour 390 × 844, la valeur que le dépôt utilisait déjà en pratique.
  MOBILE = [ 390, 844 ].freeze

  # `devicePixelRatio` des captures, constant et nommé. Le mobile capture à 2,
  # comme un vrai téléphone : un PNG mobile fait donc 780 px de LARGE pour un
  # rendu de 390 px CSS. **C'est 390 qui juge une mise en page**, jamais 780 —
  # 780 n'est que la finesse du fichier. Le desktop capture à 1 : 1440 px CSS,
  # 1440 px de PNG.
  DESKTOP_DPR = 1
  MOBILE_DPR  = 2

  # Les deux vues de toute capture : libellé, taille CSS, dPR, drapeau `mobile`
  # de l'émulation (il gouverne la prise en compte du `<meta viewport>` et
  # l'autosizing du texte — sans lui, un « mobile » de 390 px reste une petite
  # fenêtre de bureau).
  VUES_CAPTURE = [
    [ :desktop, DESKTOP, DESKTOP_DPR, false ],
    [ :mobile,  MOBILE,  MOBILE_DPR,  true  ]
  ].freeze

  # Chrome SYSTÈME par défaut (#518, 2026-08-08) : le Chrome for Testing 149
  # épinglé est devenu incompatible avec macOS mis à jour — son renderer gèle
  # (« Timed out receiving message from renderer ») sur toute page, dès la
  # connexion. Le Chrome système (151) passe en ~4 s, selenium-manager assortit
  # le driver tout seul. Les frappes perdues qui avaient motivé l'épinglage
  # (Chrome 150, 2026-07-21) sont neutralisées depuis par `js_fill`/`js_submit`
  # — la saisie est déterministe, plus au clavier.
  #
  # PINNED_CHROME=1 ré-épingle 149 en secours si une version système casse :
  #   npx -y @puppeteer/browsers install chrome@149.0.7827.155 --path ~/.cache/test-browsers
  PINNED_CHROME_BIN = File.expand_path(
    "~/.cache/test-browsers/chrome/mac_arm-149.0.7827.155/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"
  )
  PINNED_DRIVER_BIN = File.expand_path("~/.cache/selenium/chromedriver/mac-arm64/149.0.7827.155/chromedriver")

  use_pinned = ENV["PINNED_CHROME"].present? && File.exist?(PINNED_CHROME_BIN) && File.exist?(PINNED_DRIVER_BIN)
  Selenium::WebDriver::Chrome::Service.driver_path = PINNED_DRIVER_BIN if use_pinned

  driven_by :selenium, using: :headless_chrome, screen_size: DESKTOP do |options|
    options.binary = PINNED_CHROME_BIN if use_pinned
    # Le shell du portail anime des blobs en boucle infinie. En headless, Chrome
    # n'atteint jamais l'état stable qu'attend le pilote et rend
    # « Timed out receiving message from renderer » sur des pages parfaitement
    # valides — le texte reste alors à `opacity: 0` (animation `both`) et Capybara
    # le voit vide. Le CSS coupe déjà ces animations en mouvement réduit : on
    # demande donc ce mode, plutôt que de retirer les animations du produit.
    options.add_argument("--force-prefers-reduced-motion")
  end

  # Connexion via le vrai formulaire (session cookie réel dans le navigateur).
  # Retente sur élément périmé / clic perdu (flakiness headless connue).
  def sign_in_as(user, password: "password")
    attempts = 0
    begin
      # ── #1042 — TUER LA DÉPENDANCE À L'ORDRE PAR LE COOKIE DE SESSION ───────
      #
      # `session[:hub_id]` décide du hub actif (`Tenancy#current_membership`), et
      # la connexion ne remet PAS la session à zéro (`start_new_session_for` ne
      # fait pas de `reset_session`). Un cookie survivant d'un test précédent
      # fait donc atterrir la connexion sur un AUTRE hub que celui que le montage
      # vient de doter — l'écran répond « Tu n'as pas accès à cette application »
      # et le banc accuse l'écran.
      #
      # Capybara remet normalement les sessions à zéro entre deux tests ; sous
      # charge, cette remise à zéro échoue parfois en silence. Constaté le
      # 2026-09-02 sur `administratio_finances`, capture à l'appui : la session
      # était sur Semisto Wallonie quand le montage avait doté Semisto Catalunya.
      #
      # Et la remise à zéro échoue EN SILENCE : Capybara le documente lui-même
      # (`selenium/driver.rb`, `clear_browser_state`) — « delete_all_cookies
      # fails when we've previously gone to about:blank, so we rescue this error
      # and do nothing instead ». Un chromedriver qui bronche sous charge suffit
      # donc à laisser les cookies en place, et la page suivante est
      # `about:blank`, où une purge ne porte sur AUCUN domaine et ne fait rien.
      #
      # D'où le détour par `/up` : un aller-retour minuscule (aucune session
      # écrite) qui pose le navigateur sur le DOMAINE de l'app, seul endroit où
      # une purge de cookies a un effet. On se connecte ensuite sur une session
      # vraiment neuve — jeton CSRF compris.
      visit rails_health_check_path
      begin
        page.driver.browser.manage.delete_all_cookies
      rescue StandardError
        nil
      end
      # 2026-12-16 — l'écran s'ouvre sur le code par email ; le mot de passe
      # est sa seconde vue.
      visit new_session_path(with: "password")
      js_fill "email_address", user.email_address
      js_fill "password", password
      js_submit "input[type=submit], button[type=submit]"
      # #1042 — le seuil PARTAGÉ, pas 5 s en dur : la connexion est le premier
      # geste de presque tous les bancs, et c'est elle qui rougissait en série
      # sous charge (« 34 échecs de connexion expirée » relevés le 2026-09-01).
      assert_no_selector "input[name=email_address]", wait: ATTENTE_SERVEUR # a quitté la page de login
    rescue Selenium::WebDriver::Error::StaleElementReferenceError, Minitest::Assertion, Capybara::ElementNotFound
      raise if (attempts += 1) >= 3
      retry
    end
  end

  # ── #1344 — LE NŒUD CAPTURÉ PEUT MOURIR AVANT LE GESTE ──────────────────────
  #
  # `js_fill`, `js_submit` et `js_click` ont tous la même forme : un `find` qui
  # CAPTURE un nœud, puis un ou plusieurs `execute_script` qui s'en servent.
  # Chaque instruction est un aller-retour WebDriver, et un rendu Turbo qui
  # remplace le nœud dans cet intervalle suffit à le périmer. Selenium lève
  # alors `StaleElementReferenceError`, et le banc meurt là où le NŒUD est mort
  # — pas là où le code a changé.
  #
  # MESURÉ le 2026-09-20 (issue #1344) : trois passages complets de 772 runs à
  # l'occasion de la fusion de neuf PR, quatre échecs, quatre fichiers, aucune
  # récidive ; trois des quatre sortaient d'ici. Tuer le run nocturne qui tenait
  # trois Chrome a fait tomber le compte de 2 à 1, pas à 0 : la charge AGGRAVE,
  # elle ne crée pas.
  #
  # CE QUE ÇA COÛTAIT, et c'est ce qui a ouvert l'issue : un banc rouge ne
  # prouvait plus rien sans un second passage complet (~25 min) à chaque fusion,
  # et l'échec ACCUSAIT LE MAUVAIS FICHIER. `PeopleFieldTest` tombait sur un
  # `<details>` pendant que la PR #1336 modifiait justement les `<details>` : il
  # a fallu un `git diff --name-only` pour innocenter #1336, après une
  # investigation entière.
  #
  # ON REJOUE LE GESTE ENTIER, `find` COMPRIS. Rejouer le script sur le même
  # nœud capturé ne peut que re-périmer : c'est la CAPTURE qu'il faut refaire.
  #
  # POURQUOI LE REJEU NE PEUT PAS DOUBLER, et c'est la seule question qui vaille
  # (#1198 a payé la mauvaise réponse ailleurs, avec un envoi parti deux fois) :
  # Selenium résout la référence de nœud AVANT d'exécuter le script. Un
  # `StaleElementReferenceError` dit donc que le script n'a PAS tourné — le clic
  # n'est pas parti, le `requestSubmit` non plus. Ce n'est pas un raisonnement :
  # `js_helpers_noeud_perime_test.rb` le MESURE sur un compteur d'invocations
  # posé dans la page, qui doit finir à exactement 1.
  #
  # SEUL `StaleElementReferenceError` déclenche une reprise. Les `flunk` du garde
  # de `js_click` (« hors de l'écran », « recouvert par ») remontent intacts et
  # tout de suite : un élément durablement inatteignable doit échouer, et vite.
  # Le même banc le vérifie en comptant les captures — un recouvrement en coûte
  # une, pas deux.
  def sur_le_noeud_vivant!(description, timeout: ATTENTE_SERVEUR)
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    reprises = 0
    begin
      yield
    rescue Selenium::WebDriver::Error::StaleElementReferenceError
      reprises += 1
      if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
        flunk("#{description} : le nœud a été remplacé sous le geste à chaque essai — " \
              "#{reprises} reprises, seuil de #{timeout} s épuisé (#1344). La page se " \
              "re-rend sans fin ; ce n'est pas une assertion métier qui tombe.")
      end
      sleep 0.05
      retry
    end
  end

  # Saisie déterministe : pose la valeur en JS + événement input. À utiliser quand
  # la frappe clavier headless perd des caractères (Chrome 150, 2026-07) — on teste
  # le comportement serveur, pas le clavier.
  def js_fill(field_locator, value)
    sur_le_noeud_vivant!("js_fill #{field_locator}") do
      el = find_field(field_locator)
      page.execute_script(
        "arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', {bubbles: true})); arguments[0].dispatchEvent(new Event('change', {bubbles: true}))",
        el, value.to_s
      )
      assert_equal value.to_s, el.value
    end
  end

  # Soumission déterministe : requestSubmit() sur le form du bouton — un clic
  # headless peut se perdre sous charge (même cause que js_fill). Turbo traite
  # requestSubmit comme un vrai submit (validation native incluse).
  def js_submit(button_selector)
    sur_le_noeud_vivant!("js_submit #{button_selector}") do
      el = find(button_selector)
      page.execute_script("arguments[0].form.requestSubmit(arguments[0])", el)
    end
  end

  # Clic déterministe — même cause que js_fill/js_submit : un clic synthétique
  # headless se perd par intermittence (mesuré sur les boutons d'un panneau
  # ouvert, visibles et non recouverts : un clic sur deux n'arrivait pas).
  # Comme le pilotage contourne le hit-testing, on VÉRIFIE d'abord que
  # l'élément est bien celui qui reçoit les clics à cet endroit — sinon un
  # bouton réellement recouvert passerait le test en restant inutilisable.
  # 2026-08-27 — le garde AMENAIT L'ÉLÉMENT À L'ÉCRAN D'ABORD, et sait
  # maintenant distinguer deux cas qu'il confondait.
  #
  # `elementFromPoint` ne regarde que le VIEWPORT : sur un point situé hors de
  # l'écran il rend `null`, et le garde traduisait ça par « recouvert ». C'est ce
  # qui est arrivé au lien des exports après #875 — la page des réglages du hub a
  # gagné onze écrans, la carte est passée sous le pli (sommet à 757 px pour une
  # fenêtre de 757), et le banc a annoncé un recouvrement qui n'existait pas.
  # Une personne, elle, aurait fait défiler.
  #
  # On défile donc avant de mesurer, et le message dit lequel des deux cas s'est
  # produit : chercher un calque fantôme coûte cher.
  #
  # ── #1073 — LE CLIC PERDU, MESURÉ : C'EST ICI QU'IL EST ÉCRIT, UNE FOIS ──────
  #
  # Plusieurs bancs portaient « le clic headless se perd (#696) » et inventaient
  # chacun son contournement — `execute_script(el.click())` recopié, `open-value`
  # posé à la main pour ouvrir un panneau sans passer par son bouton. La cause
  # n'avait jamais été cherchée. Elle l'a été le 2026-09-03, sur
  # `[data-testid=pack-edit-toggle]` de la page d'une formation, avec un
  # MutationObserver posé sur l'attribut `data-disclosure-open-value` comme
  # oracle — donc sans dépendre d'un écouteur de clic qui pourrait, lui, mentir.
  #
  # CE QUI EST MESURÉ, et qui n'était pas connu :
  #   * `find(sel).click` (clic Selenium natif) ne produit AUCUNE mutation :
  #     12/12, puis 8/8, puis 6/6 tentatives, sans une seule exception levée.
  #     Chromedriver rend la main comme si tout s'était bien passé.
  #   * `page.execute_script("el.click()")` la produit à tous les coups.
  #   * `find(sel).send_keys(:enter)` échoue AUSSI — et c'est le fait qui tranche :
  #     le clavier n'a pas de coordonnées. Ce n'est donc ni un recouvrement, ni un
  #     mauvais point de clic. L'entrée synthétisée n'arrive tout simplement pas.
  #   * Un `Input.dispatchMouseEvent` envoyé en CDP au centre du bouton échoue de
  #     la même façon, alors que `document.elementFromPoint` à ce point-là rend
  #     bien le bouton : le pilote et la page ne voient pas la même chose.
  #   * Le même clic natif ARRIVE sur un élément déjà visible sans défilement (le
  #     `h1` de la page, `[data-testid=add-category]` en haut d'écran), et il est
  #     arrivé une fois sur ce bouton-là : l'échec est massif, pas absolu.
  #
  # CE QUI N'EST PAS TRANCHÉ : pourquoi Chrome jette ces événements. Le faisceau
  # (échec dès qu'un défilement ou un redimensionnement a eu lieu, succès sur ce
  # qui tient dans le viewport initial) désigne la synchronisation entre le
  # routeur d'entrée du navigateur et l'état de défilement du rendu — c'est-à-dire
  # la tuyauterie de Chrome/chromedriver, pas une ligne de Terranova. Aucun
  # changement de produit ne peut la réparer.
  #
  # LA CONSÉQUENCE, ET ELLE EST SIMPLE : `js_click` est LA parade du dépôt, et
  # elle est écrite ici seulement. Un banc qui doit cliquer un déclencheur sous le
  # pli l'appelle — il ne réécrit pas son propre `execute_script`, et il n'ouvre
  # PAS un panneau en posant `data-disclosure-open-value` à la main (ce qui ne
  # teste plus le bouton, seulement le CSS). Le garde ci-dessus est ce qui rend la
  # substitution honnête : il refuse de cliquer ce qu'une personne ne pourrait pas
  # atteindre.
  #
  # #1094 — LA SIGNATURE EST CELLE DE `find`. Elle ne prenait qu'un sélecteur CSS,
  # et les bancs qui devaient viser par le TEXTE (`find("… button", text: "🎉")`,
  # `click_on "Créer"`) retombaient donc sur `.click` — c'est-à-dire précisément
  # sur le clic que la mesure ci-dessus dit perdu. On passe les arguments tels
  # quels à `find` : `js_click("[data-testid=x]")`, `js_click("li", text: "Zoé")`
  # et `js_click(:button, "Créer")` marchent tous les trois.
  #
  # #1344 — LE GESTE ENTIER SE REJOUE sur nœud périmé : `find`, défilement,
  # garde et clic forment un tout, et c'est `sur_le_noeud_vivant!` qui le tient.
  # Le garde, lui, n'est pas concerné — il échoue toujours, et tout de suite.
  #
  # #1344 — `evenement:` POUR CE QUI EST CÂBLÉ À L'ENFONCEMENT. `el.click()` ne
  # dispatche QUE `click` : un écouteur posé sur `mousedown` — le
  # `people-picker`, dont les options se choisissent avant qu'un clic existe —
  # ne le voit jamais, et le banc rougit sur la CONSÉQUENCE absente, loin de la
  # cause. Le geste reste scripté, donc immunisé contre le clic perdu (#1073) et
  # contre un `<li>` que chromedriver déclare « non interactable » ; Stimulus
  # écoute par `addEventListener` et répond à l'événement fabriqué comme au
  # vrai. LE GARDE NE BOUGE PAS : on ne dispatche rien sur ce qu'une personne ne
  # pourrait pas atteindre.
  def js_click(*args, evenement: nil, **options)
    selector = args.map(&:to_s).join(" ")
    sur_le_noeud_vivant!("js_click #{selector}") do
      el = find(*args, **options)
      page.execute_script("arguments[0].scrollIntoView({ block: 'center', inline: 'nearest' })", el)
      etat = page.evaluate_script(<<~JS, el)
        ((node) => {
          const r = node.getBoundingClientRect()
          const cx = r.left + r.width / 2, cy = r.top + r.height / 2
          const dedans = cy >= 0 && cy <= window.innerHeight && cx >= 0 && cx <= window.innerWidth
          if (!dedans) return "hors-ecran"
          const top = document.elementFromPoint(cx, cy)
          if (top === node || node.contains(top)) return "ok"
          return (top && top.tagName ? top.tagName.toLowerCase() : "rien")
        })(arguments[0])
      JS
      case etat
      when "ok"         then nil
      when "hors-ecran" then flunk("#{selector} reste hors de l'écran même après défilement")
      else                   flunk("#{selector} est recouvert par <#{etat}> : un vrai clic n'y arriverait pas")
      end
      if evenement
        page.execute_script(
          "arguments[0].dispatchEvent(new MouseEvent(arguments[1], { bubbles: true, cancelable: true }))",
          el, evenement.to_s
        )
      else
        page.execute_script("arguments[0].click()", el)
      end
    end
  end

  # ── #1074 — OUVRIR UN TIROIR `<details>`, ET SAVOIR QU'IL EST OUVERT ─────────
  #
  # CAUSE NOMMÉE : le clic Selenium sur un `<summary>` ne porte pas de façon
  # fiable sur ce projet. Il est AVALÉ — le tiroir reste fermé — ou JOUÉ DEUX
  # FOIS, ce qui l'ouvre puis le referme ; dans les deux cas l'attribut `open`
  # ne bascule pas, et rien ne le dit. Trois bancs le contournaient déjà chacun
  # à sa façon (`administratio_tva_test` : « le clic headless est parfois avalé
  # ou double » ; `docs_files_parity_test` : « selenium ne clique pas le summary
  # de façon fiable » ; `schedule_composer_actions_test` : « le clic synthétique
  # Selenium sur <summary> est flaky sur ce projet »), et `bin/system-tests`
  # l'écrit en tête de fichier : sous plusieurs Chrome headless, les clics
  # synthétiques se perdent.
  #
  # Ce qui rend le motif COÛTEUX, et c'est ce que #1074 a payé : le tiroir resté
  # fermé n'échoue pas là où il casse. Il échoue plus loin, sur le premier nœud
  # que le tiroir contenait — « geo-source a un texte vide », « geo-eye-ortho
  # est introuvable » — et le relevé accuse alors une fonctionnalité qui va
  # parfaitement bien. Deux ISC ont été déclarés cassés pour ça.
  #
  # On déplie donc PAR `js_click` (qui vérifie d'abord le hit-testing réel :
  # personne ne passe si le `<summary>` est recouvert ou hors écran — c'est
  # PLUS strict que `.click`, pas moins), et on EXIGE ensuite l'attribut `open`.
  # Un tiroir qui ne s'ouvre pas rougit désormais en le disant.
  # Pas de projet présélectionné dans le tiroir de pointage (Michael, 2026-09-06,
  # après la démo du Semisto Day) : un banc qui soumet le tiroir CHOISIT d'abord
  # son projet, par le sélecteur enrichi — le geste même de la personne. `nom`
  # est le libellé exact de l'option ; la recherche le cadre, le premier visible
  # est donc lui.
  def choisir_le_projet_du_tiroir!(nom)
    js_click "[data-testid=tray-timesheet-project-button]"
    assert_selector "[data-testid=tray-timesheet-project-search]"
    js_fill "project_q", nom
    js_click "[data-testid=tray-timesheet-project-list] [data-value]:not([hidden])"
    assert_selector "[data-testid=tray-timesheet-project-button]", text: nom
  end

  def ouvrir_le_tiroir!(selecteur)
    return if has_selector?("#{selecteur}[open]", visible: :all, wait: 0)
    js_click "#{selecteur} summary"
    assert has_selector?("#{selecteur}[open]", visible: :all, wait: ATTENTE_SERVEUR),
           "le tiroir #{selecteur} ne s'est pas ouvert : le clic sur son <summary> n'a pas porté"
  end

  # ── #1042 — UNE FRAPPE CLAVIER QUI ARRIVE VRAIMENT ───────────────────────────
  #
  # `js_fill` règle le cas des champs de formulaire, mais un éditeur riche
  # (Lexxy, `contenteditable`) doit recevoir de VRAIS événements d'entrée : c'est
  # eux que l'autosave écoute (`lexxy:change`). On garde donc `send_keys` — et on
  # le rejoue, parce que la frappe headless se perd sous charge exactement comme
  # les clics et les remplissages que les helpers ci-dessus neutralisent déjà.
  #
  # Relevé le 2026-09-02 sur `meeting_notes` à une charge de 42 : la garde du
  # banc (« la frappe a bien atterri AVANT qu'on attende la base ») a fait son
  # travail et montré un éditeur resté vide.
  #
  # On VIDE avant de retaper : une frappe à moitié arrivée, rejouée telle quelle,
  # donnerait un texte doublé au lieu du texte attendu — un faux vert bien pire
  # que le rouge qu'on corrige.
  #
  # ── #1198 — LE RATTRAPAGE REJOUAIT LE GESTE QUI VENAIT D'ÉCHOUER ────────────
  #
  # Deux gestes synthétiques vivaient dans ce helper, et le rejeu les remettait
  # tous les deux : `zone.click` pour POSER LE CURSEUR, puis `send_keys` pour
  # écrire. Le clic synthétique est précisément ce que #1073 a mesuré perdu sous
  # charge ; un helper qui rejoue le même clic perdu ne rattrape rien, il refait
  # le tirage au sort. C'est le diagnostic que l'agent de la tranche B1 du
  # Builder (#1181, PR #1201) a posé après cinq bancs rouges de suite, et il
  # avait raison : le défaut est ici, pas dans les bancs appelants.
  #
  # `frapper_dans_lediteur!` n'a donc plus de corps propre — il délègue à
  # `saisir_dans_lediteur!`, qui pose le curseur par l'API Selection (un appel
  # DOM direct, qui ne peut pas se perdre) et écrit par `insertText`. Il garde
  # sa seule spécificité : ses appelants visent le `[contenteditable]` et
  # veulent en plus l'oracle sur le TEXTE RENDU, parce que c'est l'écran qu'ils
  # mesurent. L'enveloppe `<lexxy-editor>` s'en déduit.
  def frapper_dans_lediteur!(selecteur, texte, extrait: texte, timeout: ATTENTE_SERVEUR)
    saisir_dans_lediteur!(enveloppe_lexxy(selecteur), texte, extrait: extrait, timeout: timeout)
    assert_selector selecteur, text: extrait, wait: timeout
    find(selecteur)
  end

  # L'enveloppe `<lexxy-editor>` qui gouverne un `[contenteditable]` visé. Les
  # appelants écrivent tantôt « … lexxy-editor [contenteditable] », tantôt
  # « [data-testid=x] [contenteditable] » (le partiel `shared/_rich_editor` pose
  # le `data-testid` SUR le `<lexxy-editor>`) : dans les deux cas, l'enveloppe
  # est ce qui précède le dernier `[contenteditable]`.
  def enveloppe_lexxy(selecteur)
    enveloppe = selecteur.sub(/\s*\[contenteditable\][^\]]*\z/, "").strip
    enveloppe.empty? ? "lexxy-editor" : enveloppe
  end

  # ── #1198 — ÉCRIRE DANS UN ÉDITEUR RICHE, ET LE PROUVER SUR L'ÉTAT DE LEXXY ──
  #
  # LE GESTE PARTAGÉ, en un seul endroit. Trois bancs portaient chacun leur copie
  # de la même dizaine de lignes — `taper_dans_le_composer` dans `ping_composer`,
  # `taper` dans `chat_send_button`, `coller_dans_lediteur!` dans `builder` — et
  # les trois avaient le même trou. Un remède écrit dans UN banc n'est pas un
  # remède du dépôt : c'est la leçon que #1094 avait déjà tirée, et qu'il a fallu
  # repayer.
  #
  # `selecteur` désigne L'ENVELOPPE `<lexxy-editor>` : c'est elle qui porte
  # `value` et `isBlank`, et c'est elle que le produit interroge.
  #
  # TROIS CHOSES QUE CE HELPER FAIT, ET QU'AUCUNE DES COPIES NE FAISAIT :
  #
  #   * IL POSE LE CURSEUR PAR L'API SELECTION. Les copies faisaient
  #     `zone.focus()` puis `document.execCommand("insertText", …)`. Or
  #     `execCommand` agit sur la SÉLECTION du document : si le focus n'a pas
  #     posé de plage à l'intérieur du `[contenteditable]` — ce qui arrive quand
  #     le document lui-même n'a pas le focus, c'est-à-dire sous plusieurs Chrome
  #     headless — la commande ne fait RIEN et rend `false` sans lever. La frappe
  #     part dans le vide, le composer reste vide, et le banc accuse ensuite le
  #     bouton « Envoyer » ou l'insertion d'emoji. Une plage posée explicitement
  #     par `createRange` + `selectNodeContents` retire la variable : c'est un
  #     appel DOM direct, il ne dépend d'aucun geste qui puisse se perdre.
  #
  #   * IL PROUVE SUR CE QUE LEXXY SAIT, pas sur ce que le DOM montre. Voir
  #     `lediteur_tient?`.
  #
  #   * IL REJOUE, et il peut le faire parce que le geste est IDEMPOTENT : la
  #     plage couvre TOUT le contenu de l'éditeur, si bien qu'une saisie répétée
  #     REMPLACE au lieu de doubler. C'est aussi ce qui remplace le vidage par
  #     `innerHTML = ""` de l'ancien `frapper_dans_lediteur!` — lequel écrivait
  #     dans le dos de Lexical, qui n'en savait rien.
  #
  # POURQUOI `insertText` ET NON `send_keys` : la réserve de #1042 (« l'autosave
  # écoute de VRAIS événements d'entrée ») reste vraie, et elle est tenue.
  # `document.execCommand("insertText")` n'est pas un événement fabriqué à la
  # main : c'est la commande d'édition du navigateur, qui émet nativement
  # `beforeinput` puis `input` avec le bon `inputType` et les bonnes plages
  # cibles — exactement le chemin d'entrée que Lexical intercepte. Mesuré sur ce
  # dépôt : après ce geste, `value` vaut `<p>à jeudi</p>`, `isBlank` est faux et
  # le bouton « Envoyer » s'allume — or il s'allume sur `lexxy:change`, que seul
  # Lexical émet. `send_keys`, lui, est mesuré perdu sous trois Chrome (#1073),
  # systématiquement sur les éditeurs Lexxy (relevé de la PR #1201).
  def saisir_dans_lediteur!(selecteur, texte, extrait: texte, timeout: ATTENTE_SERVEUR)
    editeur_pret!(selecteur)
    # L'oracle SONDE pendant un budget dérivé du seuil partagé au lieu de rendre
    # la main aussitôt : Lexical réconcilie son arbre en différé, et une lecture
    # immédiate ferait rejouer la saisie sur un éditeur qui l'a déjà acceptée.
    # `rejouer_le_geste!` n'attend pas pour nous — son `using_wait_time` ne
    # gouverne que les prédicats Capybara, et `lediteur_tient?` n'en est pas un.
    arrive = -> { patienter_jusqua(timeout / 8.0) { lediteur_tient?(selecteur, extrait) } }
    rejouer_le_geste!("la saisie #{texte.inspect} dans #{selecteur}", timeout: timeout,
                      arrive: arrive) do
      page.execute_script(<<~JS, find("#{selecteur} [contenteditable]", visible: :all), texte)
        const zone = arguments[0]
        zone.focus()
        const plage = document.createRange()
        plage.selectNodeContents(zone)
        const selection = window.getSelection()
        selection.removeAllRanges()
        selection.addRange(plage)
        document.execCommand("insertText", false, arguments[1])
      JS
    end
  end

  # CE QUE LEXXY SAIT, PAS CE QUE LE DOM MONTRE — et c'est la moitié de #1198.
  #
  # Les copies locales vérifiaient leur frappe par `assert_selector … text:` ou
  # par `textContent`, c'est-à-dire sur le DOM. Or le DOM peut porter du texte
  # que l'éditeur n'a jamais accepté : entre l'apparition du `[contenteditable]`
  # et le branchement de Lexical, une écriture entre dans le nœud et pas dans
  # l'état de l'éditeur. `value` reste alors `<p><br></p>`, `isBlank` reste vrai
  # — et c'est `isBlank` que lit `chat_composer_controller.js`, pour allumer le
  # bouton comme pour autoriser ⌘/Ctrl+Entrée. Le banc croyait sa frappe arrivée,
  # le produit tenait le composer pour VIDE, et les deux rouges de `main`
  # suivaient mécaniquement. Le `Expected: "à jeudi" / Actual: ""` de l'issue est
  # le même écart vu un instant plus tard, quand Lexical réconcilie et efface ce
  # qu'il n'a jamais accepté.
  #
  # On compare sur le TEXTE de `value` (le HTML que l'éditeur sérialise et que le
  # formulaire enverra), insensible à l'espace insécable que le navigateur pose à
  # la place d'une espace finale.
  # Sonde une condition JS jusqu'à ce qu'elle soit vraie, ou jusqu'au budget.
  # Le pendant de `Capybara.using_wait_time` pour ce qui n'est pas un prédicat
  # Capybara — et comme lui, il rend la main DÈS que la condition est vraie :
  # il ne coûte rien quand tout va bien.
  def patienter_jusqua(budget)
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + budget
    loop do
      return true if yield
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
      sleep 0.05
    end
  end

  def lediteur_tient?(selecteur, texte)
    page.evaluate_script(<<~JS, selecteur, texte.to_s.tr(" ", " "))
      (() => {
        const champ = document.querySelector(arguments[0])
        if (!champ || !("isBlank" in champ)) return false
        if (champ.isBlank) return false
        const bac = document.createElement("div")
        bac.innerHTML = String(champ.value ?? "")
        return bac.textContent.replace(/\\u00a0/g, " ").includes(arguments[1])
      })()
    JS
  end

  # ── #1094 — ATTENDRE L'ÉDITEUR, PAS SON ENVELOPPE ────────────────────────────
  #
  # `<lexxy-editor>` est dans le HTML servi ; son `[contenteditable]` n'existe
  # qu'après l'upgrade du custom element, c'est-à-dire après le chargement du
  # module par importmap. Entre les deux, la page est là, l'éditeur ne l'est pas.
  #
  # #1042 avait nommé le piège et l'avait réparé DANS `lexxy_migration` : « on
  # attendait l'enveloppe `lexxy-editor`, le script saisissait son
  # `[contenteditable]` interne ». La réparation n'était pas partagée, et deux
  # autres bancs du même lot reproductible portaient encore l'attente courte —
  # `chat_send_button` et `ping_composer`, qui attendaient
  # `[data-testid=ping-composer-field]` (le custom element) puis pilotaient son
  # `[contenteditable]` par `document.querySelector`. Sur une machine chargée,
  # ce `querySelector` rend `null` : soit le script lève sur `null.focus()`, soit
  # la frappe part dans le vide et le composer reste vide — auquel cas le bouton
  # « Envoyer » demeure inerte et le banc accuse l'envoi.
  #
  # Vérifié le 2026-09-06 (sonde jetable, SYSTEM_TEST_WORKERS=1) : `contenteditable`
  # n'apparaît nulle part dans le Ruby ni dans les vues du gem Lexxy 0.9.31 —
  # uniquement dans son JS. L'attente sur l'enveloppe ne prouve donc rien.
  #
  # ── #1198 — ET IL RESTAIT UN TROISIÈME CRAN : LE NŒUD EXISTE AVANT LEXICAL ──
  #
  # `[contenteditable]` est posé par l'upgrade du custom element. Lexical s'y
  # branche APRÈS, et c'est à ce moment-là — dans `setRootElement`, la MÊME
  # fonction qui enregistre ses écouteurs d'événements — qu'il écrit
  # `data-lexical-editor="true"` sur la racine qu'il gouverne. Vérifié dans le
  # bundle du gem (lexxy 0.9.31, `app/assets/javascript/lexxy.js`, unique
  # occurrence écrivante : `…r.wordBreak="break-word",
  # t.setAttribute("data-lexical-editor","true"), … this._config.disableEvents||`
  # suivi de l'enregistrement des écouteurs). L'attribut n'est donc pas une
  # heuristique : c'est le signal que Lexical ÉCOUTE.
  #
  # Entre les deux crans, le nœud accepte l'écriture et l'éditeur n'en sait rien
  # — c'est exactement la fenêtre que `lediteur_tient?` décrit. L'attente la
  # ferme. Elle est gratuite (l'attribut arrive de toute façon) et elle retire
  # une variable. `builder_test` la portait en local sous le nom
  # `editeur_branche!` depuis la PR #1201 ; elle vit ici désormais.
  def editeur_pret!(selecteur = "lexxy-editor")
    assert_selector "#{selecteur} [contenteditable][data-lexical-editor=true]",
                    visible: :all, wait: ATTENTE_SERVEUR
  end

  # ── #1094 — UNE TOUCHE QUI ARRIVE VRAIMENT, ET QUI RESTE UNE TOUCHE ──────────
  #
  # `js_click` neutralise le clic perdu, `frapper_dans_lediteur!` la frappe perdue
  # dans un éditeur riche. Il restait la TOUCHE ISOLÉE — Échap, Entrée, une flèche
  # — qu'aucun des deux ne couvre, et que #1073 a mesurée perdue exactement comme
  # les autres (« `find(sel).send_keys(:enter)` échoue AUSSI — et c'est le fait
  # qui tranche : le clavier n'a pas de coordonnées »).
  #
  # Relevé le 2026-09-06 sur `timesheet_tray` (« Échap referme le panneau »),
  # charge 107 : « expected not to find visible css [tray-timesheet-form], found
  # 1 match » — le panneau était resté ouvert parce qu'Échap n'était jamais
  # arrivé. Le banc accusait alors `closeOnEsc`, qui va très bien.
  #
  # CE QU'ON NE FAIT PAS, et c'est ce qui rend la parade honnête : on ne
  # remplace pas la touche par un `KeyboardEvent` fabriqué en JS. Un tel
  # événement passerait même si plus rien n'écoutait le clavier, et le banc ne
  # testerait plus le raccourci mais sa propre injection. On REJOUE donc la vraie
  # frappe tant que sa conséquence n'est pas là, bornée par le seuil partagé.
  #
  # Le bloc rend la CONSÉQUENCE observable (« le panneau est refermé »,
  # « l'éditeur a gagné une ligne »).
  #
  # ── #1198 — ON REJOUE JUSQU'À CE QUE LA TOUCHE SOIT REÇUE, PAS JUSQU'À SA
  #            CONSÉQUENCE ─────────────────────────────────────────────────────
  #
  # Le helper rejouait la touche tant que sa CONSÉQUENCE manquait, sous un budget
  # dérivé (le huitième du seuil partagé, soit 2,5 s). Le raisonnement confond
  # deux états que rien ne distingue depuis le site d'appel : une conséquence
  # ABSENTE (la touche s'est perdue — il faut rejouer) et une conséquence EN VOL
  # (la touche est arrivée, l'aller-retour serveur n'est pas rentré — il ne faut
  # SURTOUT pas rejouer). CLAUDE.md écrit déjà que sous trois workers un
  # aller-retour dépasse régulièrement les 5 s : le budget de 2,5 s tombe donc
  # dans la fenêtre, et ⌘/Ctrl+Entrée repart sur un envoi qui était simplement en
  # cours — deux messages là où le banc en attend un.
  #
  # #1094 reconnaissait le trou en laissant la charge de l'idempotence « à
  # l'appelant ». Personne ne peut la tenir de là : l'information qui manque est
  # de savoir si la touche est ARRIVÉE, et elle n'est pas dans la conséquence.
  #
  # ON LA MESURE DONC. Un journal posé sur `document` en phase de CAPTURE compte
  # les `keydown` reçus : aucun `stopPropagation` applicatif ne peut le faire
  # mentir, et un `preventDefault` ne l'empêche pas de compter. Tant que le
  # compteur reste à zéro, la touche s'est perdue et se rejoue sans risque —
  # c'est le seul rejeu sûr, parce qu'un geste qui n'est jamais arrivé n'a rien
  # produit. Dès qu'elle est reçue, on ne rejoue PLUS RIEN et sa conséquence a
  # droit au seuil PARTAGÉ en entier.
  #
  # CE QU'ON NE FAIT TOUJOURS PAS, et la réserve de #1094 tient : on ne remplace
  # pas la touche par un `KeyboardEvent` fabriqué. Un tel événement passerait
  # même si plus rien n'écoutait le clavier, et le banc ne testerait plus le
  # raccourci mais sa propre injection.
  #
  # Un échec dit désormais LEQUEL des deux défauts on a : « jamais reçue » (le
  # geste se perd, #1073) ou « reçue, conséquence absente » (le produit).
  def frapper_touche!(selecteur, touche, timeout: ATTENTE_SERVEUR, &arrive)
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    until touche_recue!(selecteur, touche, budget: timeout / 8.0)
      if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
        flunk("la touche #{touche.inspect} sur #{selecteur} n'a JAMAIS été reçue par la page en " \
              "#{timeout.round} s : le geste synthétique se perd sous charge (#1073). Ce n'est pas " \
              "le produit qui est en cause.")
      end
    end

    return if Capybara.using_wait_time(timeout) { arrive.call }

    flunk("la touche #{touche.inspect} sur #{selecteur} a bien été REÇUE par la page, et sa " \
          "conséquence n'est jamais venue en #{timeout.round} s. Ce n'est donc pas un geste perdu " \
          "(#1073) : c'est la conséquence attendue qui manque.")
  end

  # Envoie la vraie touche et dit si la page l'a REÇUE. Le journal est posé sur
  # `document` en phase de CAPTURE — aucun `stopPropagation` applicatif ne peut
  # le faire mentir, et un `preventDefault` ne l'empêche pas de compter. Les
  # MODIFICATEURS seuls ne comptent pas : un `[:control, :enter]` dont seul le
  # Control serait arrivé passerait sinon pour un chord délivré.
  #
  # Le budget d'attente descend PAR CALCUL du seuil partagé (CLAUDE.md : un seuil
  # recopié est un seuil qui diverge). Il est court parce que la livraison d'une
  # touche est quasi synchrone du retour de la commande WebDriver — c'est sa
  # PERTE qui est l'événement rare, pas son retard.
  def touche_recue!(selecteur, touche, budget:)
    page.execute_script(<<~JS)
      window.__tnTouchesRecues = 0
      if (!window.__tnJournalDesTouches) {
        window.__tnJournalDesTouches = true
        document.addEventListener("keydown", (e) => {
          if (![ "Control", "Meta", "Shift", "Alt" ].includes(e.key)) window.__tnTouchesRecues++
        }, true)
      }
    JS
    find(selecteur).send_keys(touche)

    patienter_jusqua(budget) { page.evaluate_script("window.__tnTouchesRecues || 0").to_i.positive? }
  end

  # ── #1094 — LE GESTE SYNTHÉTIQUE, REJOUÉ JUSQU'À SA CONSÉQUENCE ──────────────
  #
  # La forme générale de la parade, dont `frapper_touche!` est le cas
  # particulier « clavier ». Tout événement qu'on FABRIQUE peut se perdre sur ce
  # projet — #1073 l'a mesuré sur le clic, le clavier ET le CDP — et le collage
  # dans un éditeur riche n'y échappe pas : mesuré le 2026-09-06, passe 1 de
  # trois, charge 86, `lexxy_migration` rendait « expected to find css
  # "lexxy-editor h2" but there were no matches » alors que le
  # `[contenteditable]` était bien là (les passes 2 et 3 sont vertes : c'est un
  # tirage au sort, pas un défaut de produit). L'événement `paste` part avant que
  # Lexical n'ait branché son écoute, et personne ne le rattrape.
  #
  # CE QUI REND LE REJEU SÛR, et c'est la seule question qui vaille : le geste
  # doit être IDEMPOTENT, POINT — et non « idempotent tant que sa conséquence
  # n'est pas là », qui était la formulation d'origine et qui ne s'instrumente
  # pas. #1198 l'a payée : ni ce helper ni le site d'appel ne savent distinguer
  # une conséquence ABSENTE d'une conséquence EN VOL, et un ENVOI est donc parti
  # deux fois alors même que l'appelant portait la précaution qu'on lui demandait.
  #
  # NE PASSER ICI QUE DES GESTES QU'ON PEUT REJOUER LES YEUX FERMÉS : un collage
  # ou une saisie qui REMPLACE la sélection entière (`saisir_dans_lediteur!`), ou
  # un geste dont l'oracle est « est-il seulement arrivé ? » (`frapper_touche!`,
  # qui mesure la réception de la touche et ne rejoue plus au-delà).
  def rejouer_le_geste!(description, arrive:, timeout: ATTENTE_SERVEUR)
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    loop do
      yield
      return if Capybara.using_wait_time(timeout / 8.0) { arrive.call }
      if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
        flunk("#{description} n'a jamais porté : le geste synthétique se perd sous charge " \
              "(#1073), et sa conséquence n'est jamais venue")
      end
    end
  end

  # ── #1094 — UNE COULEUR QUI EST ARRIVÉE, PAS UNE COULEUR QUI NE BOUGE PLUS ───
  #
  # `timesheet_tray_test` et `timesheet_tray_1036_test` portaient chacun leur
  # copie d'un `teinte_posee` qui attendait DEUX LECTURES IDENTIQUES à 80 ms
  # d'intervalle, avec un budget de 2 secondes en dur. Le raisonnement — « une
  # valeur opaque ne dit pas qu'on est arrivé, deux lectures identiques, si » —
  # a un trou : la valeur de DÉPART est stable elle aussi. Deux lectures prises
  # avant que le recalcul de style n'ait eu lieu sont identiques, et le helper
  # rendait alors la teinte d'AVANT le clic.
  #
  # Mesuré le 2026-09-06, charge 107, banc `timesheet_tray` : « le segment
  # choisi porte la pastille d'ENCRE loam-900. Expected: [27, 23, 18] Actual:
  # [0, 0, 0] » — c'est-à-dire `rgba(0, 0, 0, 0)`, le fond TRANSPARENT du segment
  # non retenu. Le helper n'avait pas lu une transition à mi-course : il avait lu
  # deux fois l'état initial. Le budget de 2 s en dur faisait le reste sous
  # charge, puisqu'il rendait la dernière valeur lue au lieu d'échouer.
  #
  # On attend donc l'ARRIVÉE : la couleur attendue, ou l'échec au bout du seuil
  # PARTAGÉ, en disant ce qu'on a lu. C'est un oracle POSITIF — il ne peut pas
  # masquer une régression de style : une couleur qui ne vient jamais rougit.
  def couleur_posee!(element, attendue:, propriete: "background-color", timeout: ATTENTE_SERVEUR)
    lue = nil
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    loop do
      lue = lire_couleur(element.native.css_value(propriete))
      return lue if lue == attendue
      break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
      sleep 0.05
    end
    assert_equal attendue, lue,
      "la #{propriete} n'a jamais atteint la valeur attendue en #{timeout.round} s (dernière lecture ci-dessus)"
    lue
  end

  # `rgb(a)` de Chrome → `[r, g, b, alpha]`. Chrome rend tantôt `rgb(...)`,
  # tantôt `rgba(..., 1)` : on compare par VALEUR, jamais par chaîne.
  def lire_couleur(brute)
    n = brute.to_s.scan(/[\d.]+/).map(&:to_f)
    [ n[0].to_i, n[1].to_i, n[2].to_i, n[3] || 1.0 ]
  end

  # ── #1215 — LA VUE MOBILE PAR ÉMULATION D'APPAREIL, JAMAIS PAR LA FENÊTRE ───
  #
  # Chrome headless REFUSE de descendre une fenêtre sous ~500 px de large. Il ne
  # lève rien : il remonte à 500, prend la capture, et le PNG part dans la PR en
  # prétendant montrer un téléphone. Relevé sur ce dépôt le 2026-09-13 (sonde
  # jetable, Chrome système, `SYSTEM_TEST_WORKERS=1`) :
  #
  #   resize_to(414, 896)                           → window.innerWidth = 500
  #   resize_to(390, 844)                           → window.innerWidth = 500
  #   screenshot_responsive (ancien helper)         → PNG mobile 500 × 753
  #   Emulation.setDeviceMetricsOverride(390 × 844) → window.innerWidth = 390 · PNG 780 × 1688
  #
  # Le coût n'est pas théorique : sur #1206, un agent a posé un correctif — un
  # bouton au texte repliable — pour un débordement qui n'était qu'un artefact du
  # recadrage à 500 px. Quatre agents (#1206, #1179, #1171, #1192) ont écrit la
  # même parade CDP chacun dans son coin parce que le helper partagé mentait ;
  # elle vit ici désormais.
  #
  # `poser_viewport!` POSE, `emuler_viewport!` pose PUIS VÉRIFIE. La séparation
  # n'est pas cosmétique : elle laisse `screenshot_viewport_test` remettre la
  # pose dans l'ancien monde pour prouver que le garde-fou mord.
  #
  # ── ET UN SECOND MENSONGE, DERRIÈRE LE PREMIER : LE DÉZOOM ──────────────────
  #
  # L'émulation seule ne suffit pas. En mode `mobile`, dès que la page est plus
  # large que l'appareil, Chrome DÉZOOME pour tout faire tenir (« shrink to
  # fit ») — mesuré sur le banc complet du 2026-09-13, `/schedule_entries/…` :
  # `visualViewport.scale = 0,585`, si bien qu'un « 390 px » était en réalité
  # composé sur 667 px de large. Trente-cinq bancs du dépôt sont dans ce cas,
  # avec des échelles allant de 0,95 à 0,40.
  #
  # Un vrai téléphone ne fait pas ça : les gabarits déclarent
  # `initial-scale=1`, l'échelle est donc 1 et le contenu qui dépasse… dépasse.
  # On pose l'échelle à 1 pour rendre ce que la personne voit vraiment.
  def poser_viewport!(largeur, hauteur, dpr:, mobile:)
    garantir_meta_viewport!
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: largeur, height: hauteur, deviceScaleFactor: dpr, mobile: mobile)
    page.driver.browser.execute_cdp("Emulation.setPageScaleFactor", pageScaleFactor: 1)
  end

  # ── ET UN TROISIÈME : LE FRAGMENT SANS GABARIT ──────────────────────────────
  #
  # Un document servi `layout: false` — un panneau que le JS va injecter, comme
  # le « jump-to » de `search_parity_test` — n'a pas de `<meta name="viewport">`.
  # En émulation mobile, Chrome lui applique alors sa largeur héritée de 980 px :
  # la mise en page se résout sur 980 et la capture « 390 » montre autre chose
  # que ce qu'elle annonce. Mesuré au banc complet du 2026-09-13.
  #
  # Les NEUF gabarits du dépôt déclarent tous `width=device-width,initial-scale=1`
  # et un tel fragment n'est jamais affiché seul en vrai — il vit dans une page
  # qui porte ce contrat. On le lui pose donc, plutôt que de photographier une
  # largeur que personne ne verra jamais.
  def garantir_meta_viewport!
    page.execute_script(<<~JS)
      if (!document.querySelector('meta[name="viewport"]')) {
        const meta = document.createElement("meta")
        meta.setAttribute("name", "viewport")
        meta.setAttribute("content", "width=device-width,initial-scale=1")
        document.head.appendChild(meta)
      }
    JS
  end

  # LE GARDE-FOU EST DANS LE HELPER, pas chez ses centaines d'appelants : une
  # capture fausse doit faire rougir le banc, jamais partir dans une PR. Aucun
  # appelant n'a à y penser, et aucun ne peut l'oublier.
  #
  # L'ORACLE EST `documentElement.clientWidth`, PAS `window.innerWidth`. Les
  # deux disent « la largeur », et ils ne disent pas la même chose :
  # `innerWidth` rend le viewport VISUEL — il suit le dézoom, et il ne se met à
  # jour qu'au `resize` suivant, donc il retarde d'un tour après un changement
  # d'échelle (mesuré : 667 alors que `visualViewport.width` valait déjà 390).
  # `documentElement.clientWidth` rend le viewport de MISE EN PAGE : la largeur
  # sur laquelle le CSS a été résolu, celle qui décide des points de rupture.
  # C'est exactement ce qu'une capture prétend montrer, et elle est exacte tout
  # de suite. Elle attrape aussi le défaut d'origine : à `resize_to(390, …)`,
  # la fenêtre reste à 500 px et `clientWidth` le dit.
  #
  # ── #1347 — ET UN QUATRIÈME MENSONGE : LA MESURE RENDUE AVANT LA FIN DU
  #    REDIMENSIONNEMENT ─────────────────────────────────────────────────────
  #
  # `clientWidth` reste le bon ORACLE — tout ce qui précède tient. Il est
  # seulement, aussi, la PREMIÈRE métrique que Blink met à jour :
  # `setDeviceMetricsOverride` pose le viewport de MISE EN PAGE sur-le-champ
  # pendant que le redimensionnement du widget, lui, est POSTÉ. Entre les deux,
  # la page répond « je fais 390 px » en continuant d'exposer les mesures de
  # l'ANCIENNE largeur. Relevé le 2026-09-21 sur `my_bar_overflow_1269_test`,
  # à l'instant même de l'échec :
  #
  #   document.documentElement.clientWidth   390    ← déjà le téléphone
  #   document.documentElement.scrollWidth   705    ← encore l'ancien widget
  #   window.innerWidth                      705    ← encore l'ancien widget
  #   le plus large élément du document      390    ← RIEN ne déborde
  #   … 500 ms plus tard, sans un seul geste : scrollWidth 390, innerWidth 390
  #
  # Le banc lisait donc la NOUVELLE `clientWidth` et l'ANCIEN `scrollWidth`
  # dans la même phrase, et annonçait « la page déborde de 315 px » sur une
  # page qui ne débordait pas d'un pixel — une fois sur trois, selon la largeur
  # que le test précédent avait laissée à la fenêtre.
  #
  # LA BARRIÈRE N'EST AUCUNE DE CES MÉTRIQUES : C'EST L'ÉVÉNEMENT `resize`.
  # Aucune valeur ne distingue « widget périmé » de « page qui déborde pour de
  # bon » — mesuré côte à côte le 2026-09-21, un décor de 900 px sur un appareil
  # de 390 rend exactement la même signature que l'état transitoire :
  #
  #                          transitoire (rien ne déborde)   vrai débordement
  #   clientWidth                        390                       390
  #   visualViewport.width               390                       390
  #   innerWidth                         705  ← périmé             900  ← légitime
  #   scrollWidth                        705                       900
  #
  # Une barrière posée sur `innerWidth == largeur` ferait donc rougir les bancs
  # qui gardent un VRAI débordement (`screenshot_viewport_test`, qui compose un
  # décor de 900 px exprès). Ce qu'on attend n'est pas une valeur, c'est un
  # ÉVÉNEMENT : le renderer dispatche `resize` quand il a fini d'appliquer la
  # nouvelle taille. On le compte, on pose un jalon avant la pose, on rend la
  # main au premier `resize` qui suit — et rien de tout cela ne regarde la
  # largeur du CONTENU, donc rien ne peut masquer un débordement réel.
  #
  # Quand la taille demandée est DÉJÀ celle du widget, aucun `resize` ne viendra
  # — et il n'y a rien à attendre. C'est le cas de `screenshot_responsive`,
  # qui repasse deux fois par la même vue, et celui d'un `en_mobile` qui suit un
  # `en_mobile`. Le jalon le dit, et on ne s'arrête pas.
  #
  # `@pose_du_viewport` garde la trace de ce qui s'est passé — `:deja_pose`,
  # `true` (le `resize` est arrivé), `false` (il n'est jamais venu) ou
  # `"document neuf"` (la page a été remplacée pendant l'attente). Ce n'est
  # pas de la décoration : c'est ce qui rend la barrière MESURABLE, donc
  # gardable. Sans elle, un banc ne pourrait constater que le résultat d'une
  # course, et resterait vert le jour où quelqu'un retirerait l'attente.
  attr_reader :pose_du_viewport

  def emuler_viewport!(largeur, hauteur, dpr:, mobile:)
    deja_pose = jalonner_le_redimensionnement!(largeur, hauteur)
    poser_viewport!(largeur, hauteur, dpr: dpr, mobile: mobile)
    @pose_du_viewport = deja_pose ? :deja_pose : attendre_le_redimensionnement!
    tracer_la_pose!(largeur, hauteur)
    obtenue = page.evaluate_script("document.documentElement.clientWidth").to_i
    assert_equal largeur, obtenue,
      "viewport de mise en page de #{obtenue} px alors que la capture demande #{largeur} px — " \
      "la capture mentirait (cf. #1215 : la FENÊTRE Chrome a un plancher à ~500 px, " \
      "seule l'émulation d'appareil descend en dessous)"
    obtenue
  end

  # #1358 — `TN_TRACE_VIEWPORT=1` rend la barrière VISIBLE, banc par banc.
  #
  # `@pose_du_viewport` est déjà l'oracle des gardes de `screenshot_viewport_test`,
  # mais un banc ordinaire ne la lit pas : quand il passe, on ne sait pas s'il a
  # ATTENDU le `resize` ou s'il a gagné la course. La différence compte, parce
  # que c'est exactement celle qui a fait chercher un défaut applicatif
  # inexistant pendant deux nuits. Une ligne par pose, sur `stderr`, hors du
  # rapport Minitest — même forme que `TN_TRACE_BASES=1`. Rien n'est tracé par
  # défaut, et rien de ce qui est tracé ne change ce que le banc fait.
  def tracer_la_pose!(largeur, hauteur)
    return unless ENV["TN_TRACE_VIEWPORT"] == "1"

    warn format("[viewport] %-58s %4d x %-4d pose_du_viewport=%s",
                "#{self.class.name}##{name}", largeur, hauteur, @pose_du_viewport.inspect)
  end

  # Le seuil est court exprès : le `resize` arrive en quelques dizaines de
  # millisecondes quand tout va bien, le pire relevé sous charge tient sous la
  # demi-seconde, et la boucle sort dès qu'il est là. Il ne coûte donc rien.
  # `SYSTEM_TEST_VIEWPORT_WAIT` pour l'ajuster.
  ATTENTE_VIEWPORT = Float(ENV.fetch("SYSTEM_TEST_VIEWPORT_WAIT", 5)).freeze

  # Pose le jalon AVANT la pose du viewport, et dit si la taille demandée est
  # déjà celle du widget — auquel cas aucun `resize` n'est à attendre. Le
  # compteur est réinstallé à chaque navigation, puisque la page est neuve.
  #
  # `hauteur: nil` compare la seule largeur — c'est ce dont a besoin le retour
  # au bureau, où la hauteur de mise en page ne vaut pas forcément celle de la
  # fenêtre (barres de défilement, chrome du navigateur) et ferait attendre un
  # `resize` qui ne viendrait jamais.
  def jalonner_le_redimensionnement!(largeur, hauteur = nil)
    page.evaluate_script(<<~JS)
      (() => {
        if (typeof window.__tnRedimensionnements !== 'number') {
          window.__tnRedimensionnements = 0
          window.addEventListener('resize', () => { window.__tnRedimensionnements++ })
        }
        window.__tnJalonRedimensionnement = window.__tnRedimensionnements
        const r = document.documentElement
        return r.clientWidth === #{largeur} &&
               (#{hauteur.nil? ? 'true' : "r.clientHeight === #{hauteur}"})
      })()
    JS
  end

  # Rend `true` dès qu'un `resize` a été dispatché depuis le jalon, `false` au
  # bout de `ATTENTE_VIEWPORT`. Le `false` n'échoue rien à lui seul : la mesure
  # qui suit reste jugée par l'assertion sur `clientWidth`, comme avant #1347.
  # C'est le banc de `screenshot_viewport_test` qui exige, lui, un vrai `true`.
  #
  # Un document neuf a perdu le compteur — une navigation Turbo au milieu de
  # l'attente, et il n'y a plus de `resize` à attendre puisqu'il n'y a plus la
  # page qui devait le recevoir. On sort au lieu d'immobiliser l'appelant
  # pendant `ATTENTE_VIEWPORT` secondes pour rien.
  def attendre_le_redimensionnement!
    fin = Process.clock_gettime(Process::CLOCK_MONOTONIC) + ATTENTE_VIEWPORT
    loop do
      etat = page.evaluate_script(<<~JS)
        (typeof window.__tnRedimensionnements !== 'number') ? 'document neuf'
          : (window.__tnRedimensionnements > window.__tnJalonRedimensionnement)
      JS
      return etat if etat != false
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= fin
      sleep 0.02
    end
  end

  # Toujours appelé en `ensure` : même une capture qui rougit doit rendre la
  # fenêtre, sans quoi le test SUIVANT hériterait d'un viewport émulé.
  #
  # #1347 — ET IL ATTEND QUE LA FENÊTRE SOIT VRAIMENT RENDUE. Le
  # redimensionnement est posté comme la pose : rendre la main avant qu'il ait
  # atterri, c'est laisser au test SUIVANT un navigateur en plein milieu d'un
  # changement de taille — l'état qui traverse les tests, et toute la
  # dépendance à l'ordre de #1347. Ici l'attente est SILENCIEUSE : la méthode
  # tourne en `ensure`, souvent pendant qu'une autre erreur remonte, et une
  # assertion posée là masquerait la vraie cause. Elle est aussi sourde à ses
  # propres erreurs : un navigateur déjà parti ne doit pas voler la cause à
  # l'exception qui remonte.
  def rendre_la_fenetre_au_desktop!
    deja_pose = begin
      jalonner_le_redimensionnement!(DESKTOP[0])
    rescue StandardError
      true
    end
    page.driver.browser.execute_cdp("Emulation.setPageScaleFactor", pageScaleFactor: 1)
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.manage.window.resize_to(*DESKTOP)
    begin
      attendre_le_redimensionnement! unless deja_pose
    rescue StandardError
      nil
    end
  end

  # ── #1225 — UN SEUL `en_mobile`, ET C'EST CELUI DU SOCLE ────────────────────
  #
  # Vingt-six bancs portaient chacun leur propre `en_mobile`, tous recopiés sur
  # le même patron : `setDeviceMetricsOverride`, `yield window.innerWidth`,
  # `clearDeviceMetricsOverride` en `ensure`. Ce patron ne franchit que le
  # PREMIER des trois mensonges relevés par #1215 — le plancher de ~500 px de la
  # fenêtre Chrome. Il ignore les deux autres, et les ignore en silence :
  #
  #   · LE DÉZOOM. En mode `mobile`, dès que la page déborde, Chrome réduit
  #     l'échelle pour tout faire tenir — 0,585 mesuré sur `/schedule_entries/…`.
  #     Les 26 copies prenaient `window.innerWidth` pour oracle, c'est-à-dire le
  #     viewport VISUEL, celui qui suit le dézoom et retarde d'un tour : un banc
  #     qui écrivait `assert_equal 390, viewport` pouvait lire 390 alors que la
  #     page était composée dézoomée, ou lire 667 sans qu'on sache pourquoi.
  #   · LE FRAGMENT SANS GABARIT. Un document servi `layout: false` n'a pas de
  #     `<meta name="viewport">` : Chrome le met en page sur sa largeur héritée
  #     de 980 px pendant que le banc annonce 390.
  #
  # `emuler_viewport!` porte les trois parades depuis #1215. Ce helper-ci ne fait
  # que les prêter à tout le monde : un banc qui écrit `en_mobile` n'a plus rien
  # à savoir de Chrome, et ne peut plus mesurer une largeur qu'il n'a pas.
  #
  # LE BLOC REÇOIT LA LARGEUR MESURÉE, jamais celle demandée. `emuler_viewport!`
  # a déjà rougi si les deux divergent — mais les bancs qui écrivent
  # `assert_equal 390, viewport` continuent ainsi de lire une VRAIE mesure, et
  # ceux qui comparent un élément au viewport comparent à la mise en page réelle.
  #
  # LA TAILLE RESTE CELLE QU'ON DEMANDE : `calendar_887` et `everything_891`
  # veulent 900 px de haut, `timesheet_tray_1036` passe sa constante. Ce qui
  # change, c'est qu'une taille demandée est désormais une taille OBTENUE.
  def en_mobile(largeur: MOBILE[0], hauteur: MOBILE[1])
    yield emuler_viewport!(largeur, hauteur, dpr: MOBILE_DPR, mobile: true)
  ensure
    # En `ensure`, comme pour les captures : un bloc qui rougit au milieu
    # laisserait sinon le viewport émulé au test SUIVANT. Gardé par
    # `screenshot_viewport_test`.
    rendre_la_fenetre_au_desktop!
  end

  # La capture passe par CDP avec un cadre EXPLICITE, en pixels CSS de la page.
  # `page.save_screenshot` rend le viewport visuel : si une échelle traînait, le
  # PNG sortirait à une autre largeur que celle annoncée. Ici, `width` px de CSS
  # donnent `width × dPR` px de fichier, toujours.
  def capturer_cadre!(chemin, cadre)
    image = page.driver.browser.execute_cdp("Page.captureScreenshot",
      format: "png", captureBeyondViewport: true, clip: cadre.merge("scale" => 1))
    File.binwrite(chemin, Base64.decode64(image["data"]))
    chemin
  end

  # Capture desktop puis mobile dans tmp/screenshots, retourne les chemins.
  def screenshot_responsive(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    paths = {}
    begin
      VUES_CAPTURE.each do |label, (largeur, hauteur), dpr, mobile|
        emuler_viewport!(largeur, hauteur, dpr: dpr, mobile: mobile)
        paths[label] = capturer_cadre!(
          dir.join("#{name}-#{label}.png").to_s,
          { "x" => 0, "y" => 0, "width" => largeur, "height" => hauteur }
        )
      end
    ensure
      rendre_la_fenetre_au_desktop!
    end
    paths
  end

  # Capture pleine page, desktop puis mobile — pour joindre à une PR une vue
  # complète de l'écran.
  #
  # #1215 — LA HAUTEUR NE PASSE PLUS PAR LE VIEWPORT. L'ancien helper étirait la
  # fenêtre à la hauteur du document ; la première version du correctif étirait
  # de même le viewport ÉMULÉ, et le banc a montré pourquoi c'est une fausse
  # route : à `390 × (hauteur du document)`, Chrome rend un `window.innerWidth`
  # de 667 px — il réajuste l'émulation quand la surface devient déraisonnable
  # (relevé sur `meeting_notes_import_test`, banc complet du 2026-09-13). Le
  # garde-fou a mordu, ce qui est exactement son travail.
  #
  # `Page.captureScreenshot(captureBeyondViewport: true)` est la primitive faite
  # pour ça : le viewport RESTE à la taille de l'appareil — donc la mise en page
  # reste celle d'un téléphone — et Chrome compose l'image au-delà du cadre
  # visible. Le dépôt s'en servait déjà dans `plist_relance_acompte_test`.
  def screenshot_fullpage(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    paths = {}
    begin
      VUES_CAPTURE.each do |label, (largeur, hauteur), dpr, mobile|
        emuler_viewport!(largeur, hauteur, dpr: dpr, mobile: mobile)
        page.execute_script("window.scrollTo(0, 0)")
        hauteur_document = page.evaluate_script(
          "Math.max(document.body.scrollHeight, document.documentElement.scrollHeight, " \
          "document.documentElement.clientHeight)"
        ).to_i
        # La LARGEUR reste celle de l'appareil, même si la page déborde : une
        # capture « téléphone » cadre ce que le téléphone montre. C'est la
        # hauteur, et elle seule, qui suit le document.
        paths[label] = capturer_cadre!(
          dir.join("#{name}-#{label}.png").to_s,
          { "x" => 0, "y" => 0, "width" => largeur, "height" => hauteur_document }
        )
      end
    ensure
      rendre_la_fenetre_au_desktop!
    end
    paths
  end

  # ── #1367 — FABRIQUER LA COLLISION AU LIEU DE L'ATTENDRE ────────────────────
  #
  # Le défaut que ce décor rend observable : quand une frame navigue avec
  # `turbo_action: "advance"`, Turbo lance APRÈS son rendu une visite Drive
  # différée (`proposeVisitIfNavigatedWithAction` → `session.visit(frame.src,
  # { willRender: false, updateHistory: false, … })`) dont la première
  # instruction, `Navigator#startVisit` → `stop()`, ANNULE la visite en cours.
  # Une navigation pleine page partie juste avant disparaît alors sans un mot.
  #
  # POURQUOI UN DÉCOR, ET PAS UNE ATTENTE. La fenêtre mesurée fait ~130 ms
  # (#1366), et l'ordre des deux évènements dépend de la vitesse de la machine :
  # un banc qui se contenterait de cliquer vite serait vert la moitié du temps
  # pour la mauvaise raison. Ce n'est pas une largeur qu'il faut élargir, c'est
  # un ORDRE qu'il faut imposer.
  #
  # CE QUE LE DÉCOR FAIT, ET RIEN DE PLUS. Il intercepte `session.visit`, GARE la
  # visite différée de frame au lieu de la laisser partir, puis la relâche au
  # premier `turbo:visit` — c'est-à-dire à l'instant précis où une navigation
  # pleine page vient de démarrer. Le relâchement passe par `queueMicrotask` :
  # une microtâche s'exécute avant toute résolution de `fetch`, donc la visite du
  # clic est GARANTIE en vol quand la visite différée la rejoint. La collision
  # devient certaine au lieu d'être probable.
  #
  # LE BANC DOIT ATTENDRE QUE LA VISITE SOIT GARÉE AVANT DE CLIQUER
  # (`attendre_la_visite_de_frame_garee!`). Sans cette attente, l'ordre resterait
  # à la merci de la machine : un clic parti avant que Turbo n'ait proposé sa
  # visite différée ne rencontrerait rien, et le banc serait vert sans avoir rien
  # éprouvé.
  #
  # AUCUN DÉLAI, AUCUN `setTimeout` DE CONFORT : le décor s'accroche à un
  # évènement, comme le correctif qu'il éprouve.
  #
  # LE DÉCOR NE PEUT PAS FABRIQUER LE VERT. Il n'ajoute aucune protection : il
  # ordonne deux évènements qui se produisent déjà. Sur `main` (sans
  # `app/javascript/frame_visit_guard.js`), il rend le banc rouge à tous les
  # coups ; avec le garde, vert. Et `collision_de_visite_de_frame` permet
  # d'ASSERTER qu'une collision a bien eu lieu — sans quoi un vert ne prouverait
  # rien du tout.
  def armer_la_collision_de_visite_de_frame!
    page.execute_script(<<~JS)
      (function () {
        if (window.collisionFrame1367) return
        var etat = { garees: 0, liberees: 0 }
        window.collisionFrame1367 = etat

        var session = window.Turbo.session
        var visiter = session.visit.bind(session)
        var garee = null

        session.visit = function (location, options) {
          options = options || {}
          if (options.willRender === false && options.updateHistory === false) {
            etat.garees += 1
            garee = function () { etat.liberees += 1; visiter(location, options) }
            return
          }
          return visiter(location, options)
        }

        addEventListener("turbo:visit", function () {
          if (!garee) return
          var relacher = garee
          garee = null
          queueMicrotask(relacher)
        })
      })()
    JS
  end

  # Le procès-verbal du décor : combien de visites différées ont été garées, et
  # combien ont été relâchées SUR une navigation en vol. `liberees` positif est
  # la preuve que la collision a eu lieu — c'est lui qu'un banc doit asserter.
  def collision_de_visite_de_frame
    lu = page.evaluate_script("window.collisionFrame1367 || null")
    return { garees: 0, liberees: 0 } if lu.nil?

    { garees: lu["garees"].to_i, liberees: lu["liberees"].to_i }
  end

  # « La visite différée de la frame est-elle proposée ? » — le seul instant où
  # cliquer a un sens pour ce banc. On attend un ÉTAT, pas une durée : le décor
  # l'expose, et le seuil partagé borne l'attente.
  def attendre_la_visite_de_frame_garee!(compte = 1)
    attendre_en_base!("la visite différée de la frame n'a jamais été proposée — " \
                      "le décor de #1367 n'a rien eu à garer") do
      collision_de_visite_de_frame[:garees] >= compte
    end
  end
end
