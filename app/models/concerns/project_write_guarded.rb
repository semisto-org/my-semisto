# ISC-1072 (#1170) — LA FRONTIÈRE D'ÉCRITURE EST ICI, PAS À L'ÉCRAN.
#
# Depuis le 2026-09-09, tout membre du hub peut OUVRIR n'importe quel projet de
# son hub en lecture (`Project.readable_in_hub`). Masquer les boutons d'écriture
# sur ces pages ne serait pas une frontière : qui sait forger une requête, ou qui
# tient un jeton d'API, écrirait quand même. La garde vit donc au MODÈLE, sur le
# chemin que TOUTE écriture emprunte — la spine (`Recording`), les recordables
# (`Recordable`) et les annexes de la spine (`Boost`, `Subscription`).
#
# Trois bornes, et chacune compte :
#
# 1. `Current.user` NUL → on ne garde rien. Un import legacy, un job, un seed,
#    une console de maintenance n'ont pas d'acteur : leur imposer une
#    appartenance de projet arrêterait la moitié du système. C'est exactement la
#    règle déjà tenue par `Recording#notifier_les_abonnes_du_conteneur` et par le
#    scan de @mentions — « pas d'acteur, pas de politique d'acteur ».
#
# 2. PAS DE PROJET RÉSOLU → on ne garde rien. Beaucoup de recordables vivent
#    hors spine au moment où on les sauve (le recordable est écrit AVANT son
#    recording, cf. `Recording.compose!`), et certains modèles annexes portent
#    des cibles hors projet (une ligne de chat, un message de ping). La garde
#    s'applique là où un projet existe, et se tait ailleurs — c'est `Recording`
#    lui-même qui referme la porte au moment où le lien au bucket est posé.
#
# 3. LE BOOKMARK N'EST PAS GARDÉ, et c'est une décision explicite de Michael :
#    « aucune action qui crée des données sur le projet — si ce n'est faire un
#    bookmark, puisque ça c'est OK ». `Bookmark` n'inclut donc pas ce concern.
#    Une trace personnelle posée SUR soi n'est pas une écriture sur le projet.
module ProjectWriteGuarded
  extend ActiveSupport::Concern

  included do
    before_save :refuser_si_projet_en_lecture_seule
    before_destroy :refuser_si_projet_en_lecture_seule
  end

  private

  def refuser_si_projet_en_lecture_seule
    actor = Current.user
    return if actor.nil?
    return if Current.geste_gouverne_ailleurs

    project = respond_to?(:projet_garde_ecriture, true) ? projet_garde_ecriture : nil
    return if project.nil?
    return if ProjectWriteGuarded.writable?(project, actor)

    raise Bibliotheque::AccesRefuse, project if project.is_a?(Library)

    raise Project::ReadOnlyAccess, project
  end

  # NB : ce concern NE DÉFINIT PAS `projet_garde_ecriture`. Ce serait le piège —
  # `Recordable` l'inclut depuis son `included do`, si bien que le concern se
  # place AU-DESSUS de `Recordable` dans la chaîne d'ancêtres et masquerait sa
  # définition. Résultat mesuré avant correction : la coche d'une to-do passait
  # en silence. Chaque modèle gardé définit donc la sienne, et `respond_to?`
  # ci-dessus laisse passer ceux qui n'en ont pas.

  # ── LE SEUL CONTOURNEMENT, ET IL EST NOMMÉ ──────────────────────────────────
  #
  # Cette garde dit « l'écriture suit l'appartenance au projet ». Il existe UNE
  # exception dans Terranova, et elle est plus ancienne que #1170 : le **passage
  # de phase d'un design**, que #1059 (ISC-950, décision Michael du 2026-09-03)
  # a explicitement ouvert aux porteurs du grant `conceptio` — « la décision
  # qu'on prend en réunion opérationnelle en regardant Design Labs : un porteur
  # du grant fait avancer un chantier dont il n'est pas membre ».
  #
  # Cette exception-là est DÉJÀ gouvernée, et ailleurs : `ConceptionWriteAccess`
  # décide qui peut écrire quoi, et `ensure_coordination_editor!` la fait
  # respecter avant d'arriver ici. La refuser au modèle reviendrait à re-trancher
  # une décision de Michael dans un concern écrit pour une AUTRE question. On la
  # laisse donc passer — mais jamais en silence : l'appelant DÉCLARE qu'il est
  # sur une porte gouvernée, et le bloc est aussi court que le geste.
  #
  # UNE SECONDE EXCEPTION, NOMMÉE AUSSI, et qui ne passe PAS par ce bloc : le
  # participant désigné d'une réunion dépose et retire SA proposition de point
  # même lecteur du projet (décision Michael, 2026-09-29, PR #1406). Elle est
  # portée par `AgendaProposal#projet_garde_ecriture`, bornée à l'auteur, au
  # dépôt et au retrait, sur CET événement.
  #
  # Toute nouvelle utilisation de ce bloc est une DÉCISION, pas une commodité :
  # elle demande une règle d'accès écrite ailleurs, et une ligne ici qui la
  # nomme. Sans ça, c'est le trou que #1170 existe pour boucher.
  def self.geste_gouverne_ailleurs
    former = Current.geste_gouverne_ailleurs
    Current.geste_gouverne_ailleurs = true
    yield
  ensure
    Current.geste_gouverne_ailleurs = former
  end

  # Mémo de requête. `Project#writable_by?` est une requête SQL ; composer un
  # message déclenche la garde sur le recordable PUIS sur son recording, et une
  # copie de gabarit en déclenche des dizaines dans le même projet. Le cache vit
  # sur `Current`, donc il meurt avec la requête (ou avec le bloc `Current.set`
  # d'un job) : aucune décision d'accès ne survit à la requête qui l'a prise.
  def self.writable?(bucket, user)
    key = [ bucket.class.name, bucket.id, user.id ]
    cache = (Current.projets_ecrivables ||= {})
    return cache[key] if cache.key?(key)

    cache[key] = bucket.writable_by?(user)
  end
end
