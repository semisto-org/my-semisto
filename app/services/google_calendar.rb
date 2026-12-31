# G1 Phase 14 (ISC-1082→1088, #1172) — LES ÉVÉNEMENTS TERRANOVA DANS L'AGENDA GOOGLE.
#
# La façade, et les quatre refus qu'elle peut opposer. Tout ce qui pousse vers
# Google passe par `GoogleCalendar.pousser!` / `.update!` / `.annuler!` /
# `.supprimer!` — le modèle, le job, l'écran, l'API, la console : une seule
# porte, donc un seul endroit à doubler dans les tests, et un seul endroit où
# l'absence de configuration se constate. Même patron que `GoogleMeet`, dont ce
# module est le frère : même compte, même jeton, même caviardage à la racine.
#
# ── LE SENS, et il n'y en a qu'un ────────────────────────────────────────────
# TERRANOVA → GOOGLE, jamais l'inverse (arbitrage Michael du 2026-09-09, ISA
# § Decisions (b)). Créer, modifier, annuler, supprimer POUSSE. Déplacer l'heure
# dans Google ne remonte RIEN : Terranova reste la source de vérité. L'aller-
# retour (webhooks, résolution de conflits) est un chantier à part, non demandé —
# ne pas l'amorcer « au cas où » : un miroir qui répond est un miroir qui ment un
# jour sur deux.
#
# ── LE LIEN MEET NE SE REDEMANDE JAMAIS ──────────────────────────────────────
# `conferenceData.createRequest` est INTERDIT ici. Le lien de visio d'une
# réunion est créé par `GoogleMeet.creer_espace!` et vit dans le champ Lieu
# (`ScheduleEntry#create_meeting_link!`) ; l'événement poussé le RECOPIE dans sa
# description et son lieu. Un seul lien, une seule vérité — en demander un
# second à Calendar mettrait la moitié des gens derrière la mauvaise porte. Un
# test le prouve (`google_calendar_test.rb`, « jamais de conferenceData »).
#
# ── LA BASCULE ───────────────────────────────────────────────────────────────
# Par HUB, ÉTEINTE par défaut (`GoogleCalendarSync`, ISC-1085). Bascule éteinte
# ou configuration absente : rien ne part, et l'application se comporte
# exactement comme avant cette tranche.
module GoogleCalendar
  class Error < StandardError
    # Le CAVIARDAGE est ici, à la racine, et pas dans chaque `raise` : aucun
    # message d'erreur de ce module ne peut porter le secret client ni le jeton
    # de rafraîchissement, quelle que soit la couche qui l'a fabriqué et quoi
    # que Google ait recopié dans son corps de réponse. Le secret est le MÊME
    # que celui de Meet — d'où le caviardeur partagé.
    def initialize(message = nil)
      message.nil? ? super() : super(Config.redact(message))
    end
  end

  # La configuration n'est pas là — et ce n'est PAS une panne (même patron que
  # `GoogleMeet::NotConfigured`) : c'est un état de première classe, qui nomme
  # ce qui manque.
  class NotConfigured < Error
    def initialize(missing = Config.missing)
      @missing = Array(missing)
      super("Google Agenda n'est pas configuré : #{@missing.join(' · ')}")
    end

    attr_reader :missing
  end

  # La bascule du hub est ÉTEINTE. Distinct de `NotConfigured` : ici rien ne
  # manque, c'est un choix — et il se raconte autrement à l'écran comme à l'API
  # (409 `google_sync_disabled` contre 422 `google_not_configured`).
  class Disabled < Error
    def initialize(message = "la synchronisation Google Agenda est désactivée pour ce hub")
      super
    end
  end

  # Google a répondu, mais mal. Le message est celui que Google donne, borné et
  # caviardé — jamais la requête, qui porte le secret client et le jeton de
  # rafraîchissement. `code` porte le slug de refus (`invalid_grant`,
  # `PERMISSION_DENIED`, `notFound`…) quand Google en donne un : c'est lui qui
  # permet de traduire le refus en geste à refaire.
  class ApiError < Error
    def initialize(message = nil, code: nil)
      @code = code
      super(message)
    end

    attr_reader :code
  end

  module_function

  # POUSSER un événement : le créer s'il n'a pas encore de jumeau Google, le
  # mettre à jour sinon. C'est l'idempotence, et elle tient tout entière à
  # `schedule_entries.google_event_id` — sans elle, corriger une heure
  # fabriquerait une seconde réunion dans l'agenda de tout le monde.
  #
  # Retourne l'identifiant de l'événement Google, ou nil quand l'entrée n'est
  # pas poussable (parent de série, entrée non composée).
  def push_event!(entry, client: Client.new, skip_unchanged: false) =
    PushResult.new(entry, client: client).push_event!(skip_unchanged: skip_unchanged)

  # Les trois autres gestes portent le nom de ce qu'ils font, et passent par le
  # même chemin gardé (bascule du hub, configuration, entrée poussable).
  def update!(entry, client: Client.new) = PushResult.new(entry, client: client).push_event!
  def annuler!(entry, client: Client.new) = PushResult.new(entry, client: client).annuler!
  def delete_item!(entry, client: Client.new) = PushResult.new(entry, client: client).delete_item!

  # Supprimer un événement Google dont l'entrée Terranova N'EXISTE PLUS : le job
  # de suppression n'a plus d'objet à relire, il ne porte que l'identifiant
  # Google et le hub qui décide de la bascule.
  def forget!(hub, google_event_id, client: Client.new)
    raise Disabled unless GoogleCalendarSync.enabled?(hub)
    raise NotConfigured unless Config.available?
    return nil if google_event_id.blank?

    client.delete_item!(google_event_id)
  end
end
