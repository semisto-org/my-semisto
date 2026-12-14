# v2 : ce que montrent les écrans du Playbook en React (`/app/playbook`), dans
# le hub courant, comme les vues v1 `playbook/index`, `playbook_chapters/show`,
# `playbook_pages/show` et `playbook_pages/historique`.
#
# Aucune règle n'est réécrite ici : qui lit, qui gère et qui écrit vient de
# `Playbook` et des recordables (`PlaybookChapter#editable_by?`,
# `PlaybookPage#visible_to?`) ; le sommaire, les pages clés à lire, la page
# précédente et suivante, l'historique (`PlaybookHistorique`) et le corps prêt
# à lire (`PlaybookHelper#playbook_corps` : un lien vidéo seul sur sa ligne
# devient le lecteur) sont ceux de la v1. Le fil de la page (commentaires,
# abonnés) est celui des autres pages v2 (`FilDuRecording`).
#
# Ce que la personne peut faire arrive dans `gestion` (admin du hub) et
# `gestes` ; les écrans d'écriture lisent `PlaybookEdition`.
class PlaybookVue
  include FilDuRecording
  include ActionView::Helpers::TranslationHelper
  include PlaybookHelper

  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :user, :hub

  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  def lecteur? = Playbook.lecteur?(user, hub) && Playbook.bucket_for(hub).present?
  def gestionnaire? = Playbook.gestionnaire?(user, hub)

  def chapitre_recording(id) = Playbook.recordings(hub, "PlaybookChapter").active.find_by(id: id)

  # Une page qu'on ne peut pas encore lire (brouillon, à valider) n'existe pas
  # pour qui ne peut pas l'écrire.
  def page_recording(id)
    r = Playbook.recordings(hub, "PlaybookPage").active.find_by(id: id)
    r if r&.recordable&.visible_to?(user)
  end

  # L'accueil : les pages clés à lire, puis les chapitres et leurs pages.
  def accueil
    {
      sommaire: sommaire,
      a_lire: a_lire.map { { id: _1.id, titre: _1.title, lien: lien_page(_1) } },
      a_lire_titre: a_lire.any? ? t("playbook.a_lire.titre", count: a_lire.size) : nil,
      gestion: gestionnaire?
    }
  end

  def chapitre(recording)
    c = recording.recordable
    pages = pages_par_chapitre[recording.id] || []
    {
      sommaire: sommaire,
      id: recording.id,
      titre: recording.title,
      description_html: html(c.description),
      coauteurs: c.coauthors.map { personne_avec_avatar(_1) },
      pages: pages.map do |p|
        page = p.recordable
        {
          id: p.id, titre: p.title, lien: lien_page(p),
          statut: page.published? ? nil : statut(page),
          cle: page.key_page,
          auteurs: page.authors.map(&:display_name).to_sentence
        }
      end,
      # Écrire une page et ordonner les pages : admin du hub ou co-auteur ;
      # modifier le chapitre (titre, co-auteurs, ordre, corbeille) : admin.
      gestes: { ecrire: c.editable_by?(user), modifier: gestionnaire? }
    }
  end

  def page(recording)
    page = recording.recordable
    chapitre = recording.parent
    editable = page.editable_by?(user)
    voisines = pages_par_chapitre[chapitre.id] || []
    i = voisines.index { _1.id == recording.id }
    precedente = voisines[i - 1] if i&.positive?
    suivante = voisines[i + 1] if i
    lecture = page.reads.find_by(user: user)
    {
      sommaire: sommaire,
      id: recording.id,
      titre: recording.title,
      chapitre: { id: chapitre.id, titre: chapitre.title, lien: lien_chapitre(chapitre) },
      auteurs: page.authors.map { personne_avec_avatar(_1) },
      mis_a_jour: t("playbook.mis_a_jour", date: I18n.l(page.updated_at.to_date, format: :long)),
      historique: page.versions.any? ? { libelle: t("playbook.historique_lien", count: page.versions.size), lien: "#{lien_page(recording)}/historique" } : nil,
      statut: page.published? ? nil : statut(page),
      revision: editable && page.review_on ? { texte: t("playbook.revision_le", date: I18n.l(page.review_on, format: :long)), echue: page.review_on <= Date.current } : nil,
      # Le corps prêt à lire de la v1 : le rendu assaini d'ActionText, où seuls
      # des lecteurs vidéo à adresse reconstruite sont ajoutés. Ses titres
      # passent sous celui de la page, pour un plan juste au lecteur d'écran.
      corps_html: page.body.present? ? corps(page) : nil,
      page_cle: page.key_page && page.published? ? {
        lue: lecture ? t("playbook.lu_le", date: I18n.l(lecture.created_at.to_date, format: :long)) : nil,
        invite: t("playbook.page_cle_invite"),
        # Qui l'a lue : pour les admins du hub, comme la v1.
        lecteurs: gestionnaire? ? {
          titre: t("playbook.lecteurs", count: page.reads.count),
          noms: page.reads.includes(:user).order(:created_at).map { _1.user.display_name }.to_sentence.presence
        } : nil
      } : nil,
      precedente: precedente && { titre: precedente.title, lien: lien_page(precedente) },
      suivante: suivante && { titre: suivante.title, lien: lien_page(suivante) },
      invite_commentaire: t("playbook.invite_commentaire"),
      # Commenter et suivre écrivent dans le QG : comme la v1, qui le lit sans
      # pouvoir y écrire (QG `invite_only` dont on n'est pas membre) lit le fil
      # sans le composeur.
      fil_ouvert: Playbook.bucket_for(hub).writable_by?(user),
      hub_id: hub.id,
      fil: fil(recording, user),
      gestes: { modifier: editable }
    }
  end

  def historique(recording)
    {
      sommaire: sommaire,
      id: recording.id,
      titre: recording.title,
      lien: lien_page(recording),
      intro: t("playbook.historique_intro"),
      vide: t("playbook.historique_vide"),
      versions: PlaybookHistorique.new(recording).entrees.map do |v|
        {
          auteur: personne_avec_avatar(v.auteur),
          libelle: t("playbook.modifie_par", nom: v.auteur.display_name, date: I18n.l(v.quand, format: :long)),
          titre: v.titre_avant == v.titre_apres ? nil : { avant: v.titre_avant, apres: v.titre_apres },
          morceaux: v.morceaux.map do |m|
            texte = m.texte
            texte = "#{texte.first(180)} … #{texte.last(180)}" if m.genre == :egal && texte.length > 400
            { genre: m.genre.to_s, texte: texte }
          end
        }
      end
    }
  end

  # The key pages this person has not read yet (« à lire »); also read by the
  # volunteer home (`Accueil::Personnel#playbook`).
  def a_lire
    @a_lire ||= Playbook.recordings(hub, "PlaybookPage").active
                        .joins("INNER JOIN playbook_pages ON playbook_pages.id = recordings.recordable_id")
                        .where(playbook_pages: { key_page: true, status: "published" })
                        .where.not(recordable_id: PlaybookRead.where(user: user).select(:playbook_page_id))
                        .order(:id).to_a
  end

  private

  def chapitres = @chapitres ||= Playbook.chapitres(hub).to_a

  def pages_par_chapitre
    @pages_par_chapitre ||= chapitres.to_h { [ _1.id, _1.recordable.visible_page_recordings(user).includes(:recordable).to_a ] }
  end

  # Le sommaire de gauche : les chapitres et les pages visibles par la personne.
  def sommaire
    {
      chapitres: chapitres.map do |c|
        {
          id: c.id, titre: c.title, lien: lien_chapitre(c),
          pages: (pages_par_chapitre[c.id] || []).map do |p|
            { id: p.id, titre: p.title, lien: lien_page(p), statut: p.recordable.published? ? nil : statut(p.recordable) }
          end
        }
      end,
      gestion: gestionnaire?
    }
  end

  def corps(page)
    fragment = Nokogiri::HTML5.fragment(playbook_corps(page).to_s)
    fragment.css("h1").each { _1.name = "h2" }
    fragment.to_html
  end

  def statut(page) = { cle: page.status, libelle: t("playbook.statuts.#{page.status}") }

  def lien_chapitre(r) = "/app/playbook/chapitres/#{r.id}"
  def lien_page(r) = "/app/playbook/pages/#{r.id}"

  def personne_avec_avatar(u)
    avatar = if u.avatar.attached?
      u.avatar.variable? ? CHEMINS.rails_representation_path(u.avatar_variant, only_path: true) : CHEMINS.rails_blob_path(u.avatar, only_path: true)
    end
    { id: u.id, nom: u.display_name, avatar_url: avatar }
  end
end
