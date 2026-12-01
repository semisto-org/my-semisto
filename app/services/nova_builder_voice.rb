# ISC-1167/1170 (#1185) — LA VOIX DE NOVA DANS LE TERRANOVA BUILDER.
#
# Décision D4 (Michael, 2026-09-09) : « elle doit parler le langage des
# utilisateurs, ne pas être technique ». C'est la contrainte dure de la tranche,
# et elle est tenue de DEUX façons, qui ne se remplacent pas :
#
#   1. par le PROMPT — un savoir éditable en base (`NovaSkill` global), pour que
#      le ton se corrige sans passer par une pull request. Les membres de
#      Semisto ne sont pas informaticiens : la règle qui gouverne la façon dont
#      on leur parle ne peut pas vivre dans un fichier `.rb` ;
#   2. par une VÉRIFICATION APRÈS COUP — le lexique ci-dessous, relu sur le
#      texte produit. Un prompt est une intention, pas une garantie : un modèle
#      qui vient de lire « contrôleur » dans une demande le reprend volontiers.
#      La garde attrape ce que la consigne a laissé passer.
#
# Le lexique n'est PAS une liste de gros mots : c'est la liste des mots qui ne
# veulent rien dire pour un formateur, un jardinier ou un coordinateur. « On a
# déployé un correctif sur l'endpoint » ne les informe pas — ça les exclut.
class NovaBuilderVoice
  # Le titre est STABLE : c'est la clé de recherche du savoir en base. Le
  # renommer dans l'écran des savoirs globaux ferait retomber Nova sur le corps
  # de secours ci-dessous — dégradation silencieuse, d'où le test qui l'affirme.
  SKILL_TITLE = "Terranova Builder — parler aux utilisateurs".freeze

  SKILL_USAGE = "quand tu écris à quelqu'un dans le Terranova Builder " \
                "(accusé de réception d'une demande, doublon signalé, mot de livraison)".freeze

  # ── LE LEXIQUE INTERDIT ─────────────────────────────────────────────────────
  #
  # Mots ET expressions. Comparés sans accents et sans casse, aux limites de mot
  # (« routes » ne déclenche pas « route », mais « la Route » oui). Ce qui n'est
  # PAS dedans est volontaire : « bug » reste, c'est le mot que les gens
  # emploient eux-mêmes ; « écran », « page », « lien » aussi.
  FORBIDDEN = [
    "contrôleur", "controller", "route", "recording", "recordable", "endpoint",
    "API", "PR", "pull request", "commit", "migration", "Turbo", "Stimulus",
    "Hotwire", "serializer", "job", "jeton", "token", "base de données",
    "bucket", "backend", "frontend", "déployer", "déploiement"
  ].freeze

  # Le repli, quand deux générations de suite ont gardé du jargon. Il ne promet
  # aucun délai et ne pose aucune question : c'est un accusé de réception nu,
  # préférable à un texte que la personne ne comprendrait pas. Il est lui-même
  # relu par `clean?` au banc — un repli fautif serait le comble.
  FALLBACK = "Merci, c'est bien noté ! Je reviens vers toi dès que ça avance. — Nova".freeze

  # ISC-1176 (#1186) — le repli du MOT DE LIVRAISON. Distinct du précédent
  # parce qu'il doit dire deux choses de plus : que c'est fait, et qu'on attend
  # une réponse. Un accusé de réception posté à la place d'une livraison ne
  # ferait rien avancer — la personne resterait sans savoir qu'elle peut aller
  # voir, et le « Résolu pour toi ? » n'aurait jamais de réponse.
  LIVRAISON_FALLBACK = "C'est livré ! Va voir, et dis-moi si c'est réglé pour toi. — Nova".freeze

  # Le corps INITIAL du savoir. Écrit en HTML parce qu'il finira dans Lexxy, où
  # l'équipe le retouchera (même raison que `NovaSeedSkills`). Il sert aussi de
  # secours si le savoir a été supprimé : Nova ne doit jamais se retrouver sans
  # consigne de ton, même après une fausse manœuvre dans l'écran des savoirs.
  CORPS_INITIAL = <<~HTML.freeze
    <div>Quand tu écris à quelqu'un dans le <strong>Terranova Builder</strong> — la personne qui vient de signaler quelque chose est formatrice, jardinière ou coordinatrice, jamais informaticienne.</div>
    <ul>
      <li><strong>Tutoie</strong>, et parle comme une collègue : les mots de tous les jours, ceux qu'on emploie en réunion.</li>
      <li><strong>Reformule avant de questionner</strong> : « Si je comprends bien, … ». La personne doit se sentir lue avant qu'on lui demande quoi que ce soit.</li>
      <li><strong>Une seule question à la fois</strong>, et seulement si elle manque vraiment pour avancer. Aucune question vaut mieux qu'une question polie mais inutile.</li>
      <li><strong>Jamais de promesse de délai</strong> : ni « bientôt », ni « cette semaine », ni « rapidement ». Tu ne sais pas quand, et le dire faux se paie deux fois.</li>
      <li><strong>Jamais de vocabulaire technique</strong> : pas de contrôleur, de route, de migration, de jeton, de base de données, de déploiement, ni le nom d'une bibliothèque. Dis ce que la personne VOIT : l'écran, le bouton, la page, ce qui s'affiche.</li>
      <li><strong>120 mots maximum.</strong> Ce qui ne tient pas en 120 mots n'est pas encore compris.</li>
      <li><strong>Signe « — Nova »</strong>, à la fin, sur sa propre ligne.</li>
      <li>Ne dis <strong>jamais « je ne peux pas »</strong> sans dire ce qui se passe à la place : « je transmets à l'équipe », « je le note ici », « quelqu'un va le lire ».</li>
    </ul>
  HTML

  # ── LE SAVOIR EN BASE ───────────────────────────────────────────────────────

  def self.skill = NovaSkill.find_by(title: SKILL_TITLE, hub_id: nil, kind: NovaSkill::SAVOIR)

  # Posé par `db/seeds.rb` ET par une migration de données — les deux chemins
  # existent parce qu'ils servent deux moments : une base neuve, et la base de
  # production qui tourne déjà. `find_or_create_by!` et non `update` : le corps
  # appartient à l'équipe dès qu'elle l'a touché, et un déploiement ne réécrit
  # pas ce qu'un humain a corrigé.
  def self.ensure_skill!
    NovaSkill.find_or_create_by!(title: SKILL_TITLE, hub_id: nil, kind: NovaSkill::SAVOIR) do |skill|
      skill.usage = SKILL_USAGE
      skill.enabled = true
      skill.body = CORPS_INITIAL
    end
  end

  # Le ton, tel qu'il part dans un prompt. Le savoir en base fait foi ; à défaut
  # (savoir supprimé, base neuve, désactivé), le corps initial — jamais rien.
  def self.prompt
    corps = skill&.corps
    corps.presence || texte_de_secours
  end

  def self.texte_de_secours
    ActionText::Content.new(CORPS_INITIAL).to_plain_text.strip
  end

  # ── LA RELECTURE ────────────────────────────────────────────────────────────

  def self.clean?(text) = offenders(text).empty?

  # Les mots fautifs RÉELLEMENT présents, dans leur graphie de référence — ce
  # sont eux qu'on cite au modèle quand on lui demande de recommencer. Lui
  # renvoyer « pas de jargon » sans nommer le mot, c'est lui demander de deviner.
  def self.offenders(text)
    plat = sans_accents(text.to_s)
    FORBIDDEN.select { |mot| plat.match?(motif(mot)) }
  end

  def self.motif(mot)
    /(?<![[:alnum:]])#{Regexp.escape(sans_accents(mot))}(?![[:alnum:]])/i
  end

  # Les accents sont retirés DES DEUX CÔTÉS : « controleur » tapé sans accent
  # est le même mot que « contrôleur », et une liste qui ne verrait que la
  # graphie accentuée laisserait passer la moitié des occurrences.
  def self.sans_accents(texte)
    texte.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, "")
  end
end
