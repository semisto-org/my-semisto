module BoostsHelper
  # #1040 — la page des boosts groupe désormais PAR ÉLÉMENT boosté : une carte
  # qui porte son type, son titre, un extrait de son contenu, et le lien vers
  # l'élément. `boostable_label` — une seule chaîne, jamais cliquable — a été
  # remplacée par ces quatre lectures ; elle disait qu'on avait été boosté sans
  # dire où aller voir.
  #
  # Le boostable est POLYMORPHE (ISC-190) : un Recording (n'importe quel
  # recordable) ou une ligne hors spine (chat, ping).

  # Le titre d'une carte est court par vocation : c'est un repère, pas le
  # contenu. L'extrait, lui, tient sur deux lignes — au-delà, on lit la page de
  # l'élément, ce que la carte permet justement de faire d'un clic.
  TITRE_MAX = 60
  EXTRAIT_MAX = 160

  # LE CHEMIN vers l'élément boosté. Il passe par `activity_item_path_for`, le
  # savoir de routage déjà écrit pour le fil d'activité — étendu là-bas, pas
  # recopié ici, aux deux natures hors spine. Ce helper n'ajoute qu'une chose :
  # l'ATTEIGNABILITÉ.
  #
  # `nil` = pas de lien. La vue rend alors le titre nu avec une mention honnête,
  # au lieu d'un lien mort : « ça ne mène nulle part » se dit, ça ne se découvre
  # pas au clic.
  def boostable_path(boostable)
    return nil unless boostable_reachable?(boostable)

    activity_item_path_for(boostable)
  end

  # « Inatteignable » = ce qui n'a plus d'écran où atterrir. La CORBEILLE en est
  # un : un élément jeté n'est plus dans son outil, et un lien vers lui promet
  # une page qu'on ne veut plus montrer. L'ARCHIVE n'en est pas un — un élément
  # archivé se consulte encore, c'est tout l'intérêt de l'archiver plutôt que de
  # le jeter. Une ligne hors spine n'a pas de statut : son atteignabilité se
  # joue plus bas, sur l'existence de son salon (`activity_item_path_for`).
  def boostable_reachable?(boostable)
    return boostable.status != "trashed" if boostable.is_a?(Recording)

    true
  end

  # LE TITRE de la carte — ce qui a été boosté, nommé.
  #   • ligne de chat        → le nom du SALON (une ligne n'a pas de titre à elle)
  #   • message de ping      → le nom de la CONVERSATION, vu par le lecteur
  #   • recording titré      → son titre
  #   • recording sans titre → le titre de son PARENT (un commentaire porte le
  #     nom de ce qu'il commente), sinon son type humanisé.
  def boostable_title(boostable)
    brut =
      case boostable
      when CampfireLine then boostable.campfire&.recording&.title
      when PingMessage  then boostable.ping_conversation&.title_for(Current.user)
      else boostable.try(:title).presence || boostable.try(:parent)&.title
      end

    (brut.presence || boostable_type_label(boostable)).to_s.strip.truncate(TITRE_MAX, omission: "…")
  end

  # Le type humanisé FR, en sourdine au-dessus du titre : « commentaire »,
  # « message de chat ». Sans lui, la carte d'un commentaire et celle du message
  # qu'il commente porteraient le même titre sans qu'on puisse les distinguer.
  def boostable_type_label(boostable)
    brut = boostable.is_a?(Recording) ? boostable.recordable_type.to_s : boostable.class.name
    cle = brut.underscore
    t("activerecord.models.#{cle}", default: cle.humanize(capitalize: false))
  end

  # L'EXTRAIT — quelques mots du contenu, pour reconnaître l'élément sans
  # l'ouvrir. Toujours du TEXTE NU : `rich_text_plain` traverse les pièces
  # jointes d'ActionText sans les rendre, et le rendu ERB échappe ensuite — un
  # corps qui contient du balisage se LIT, il ne s'exécute pas.
  #
  # Les corps hors spine se lisent sur la colonne `body`, qui est le MIROIR
  # texte du corps riche (posé par `mirror_rich_body_into_body`) : reconnaître
  # une ligne de chat ou un ping ne coûte aucune requête ActionText.
  def boostable_excerpt(boostable)
    texte =
      case boostable
      when Recording then recording_excerpt_source(boostable)
      else boostable.try(:body).to_s.squish.presence
      end
    return nil if texte.blank?

    texte.truncate(EXTRAIT_MAX, separator: " ", omission: "…")
  end

  private

  # Deux sources, dans cet ordre : le CORPS du recordable (message, commentaire,
  # document), sinon ses NOTES (une to-do n'a pas de corps, elle a des détails).
  def recording_excerpt_source(recording)
    recordable = recording.recordable
    return nil unless recordable

    rich_text_plain(recordable.try(:body)) || rich_text_plain(recordable.try(:notes))
  end
end
