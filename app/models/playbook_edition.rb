# v2 : ce que montrent les écrans d'écriture du Playbook en React, comme les
# vues v1 `playbook_chapters/edit`, `playbook_pages/new`, `playbook_pages/edit`
# et `playbook/corbeille`. Les gestes eux-mêmes sont ceux de la v1
# (`PlaybookChapter.compose!`, `PlaybookPage.compose!`, `#revise!`,
# `#set_authors!`, `PlaybookOrdre`, la corbeille de la spine) ; les droits
# restent ceux de `Playbook` et des recordables.
#
# Un texte riche qui porte des pièces jointes (image, vidéo, document) ne se
# reprend pas dans l'éditeur de l'app, qui ne sait pas les garder : il se
# modifie dans l'écran v1, dont l'adresse arrive toujours dans `v1` : c'est
# aussi là qu'on ajoute une image ou un document à un texte qui n'en a pas.
class PlaybookEdition
  include FilDuRecording
  include ActionView::Helpers::TranslationHelper

  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :user, :hub

  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  # Le chapitre à modifier (admins) : titre, présentation, co-auteurs, rang.
  def chapitre(recording)
    c = recording.recordable
    rangs = Playbook.chapitres(hub).map(&:id)
    coauteurs = c.coauthorships.includes(:user).map(&:user)
    {
      id: recording.id,
      titre: recording.title,
      lien: "/app/playbook/chapitres/#{recording.id}",
      description: texte_riche(c.description),
      v1: CHEMINS.edit_playbook_chapter_path(recording),
      coauteurs: coauteurs.map { personne(_1) },
      candidats: (membres - coauteurs).map { personne(_1) },
      rang: { position: rangs.index(recording.id).to_i + 1, total: rangs.size }
    }
  end

  # Le formulaire d'une nouvelle page : l'auteur proposé est la personne.
  def nouvelle_page(chapitre_recording)
    {
      chapitre: { id: chapitre_recording.id, titre: chapitre_recording.title, lien: "/app/playbook/chapitres/#{chapitre_recording.id}" },
      **reglages_communs,
      auteurs: [ user.id ]
    }
  end

  def page(recording)
    page = recording.recordable
    chapitre = recording.parent
    {
      id: recording.id,
      titre: recording.title,
      lien: "/app/playbook/pages/#{recording.id}",
      chapitre: { id: chapitre.id, titre: chapitre.title, lien: "/app/playbook/chapitres/#{chapitre.id}" },
      corps: texte_riche(page.body),
      v1: CHEMINS.edit_playbook_page_path(recording),
      statut: page.status,
      page_cle: page.key_page,
      revision_le: page.review_on&.iso8601,
      auteurs: page.page_authors.map(&:user_id),
      **reglages_communs
    }
  end

  # La corbeille du Playbook (admins) : chapitres et pages supprimés, sans
  # limite de temps.
  def corbeille
    jetes = Playbook.recordings(hub, %w[PlaybookPage PlaybookChapter])
                    .where(status: "trashed").includes(:parent).order(trashed_at: :desc, id: :desc)
    {
      intro: t("playbook.corbeille_intro"),
      vide: t("playbook.corbeille_vide"),
      elements: jetes.map do |r|
        {
          id: r.id,
          titre: r.title,
          genre: t(r.recordable_type == "PlaybookChapter" ? "playbook.genre_chapitre" : "playbook.genre_page"),
          chapitre: r.parent&.title,
          supprime_le: t("playbook.supprime_le", date: I18n.l(r.trashed_at || r.updated_at, format: :short))
        }
      end
    }
  end

  # Les auteurs choisis, bornés aux membres du hub, dans l'ordre reçu ; au
  # moins un (la personne), comme la v1.
  def auteurs_choisis(ids)
    ids = Array(ids).map { Integer(_1, exception: false) }.compact.uniq
    ids = hub.users.where(id: ids).pluck(:id).sort_by { ids.index(_1) }
    ids.presence || [ user.id ]
  end

  def membres = @membres ||= hub.users.where(kind: "human").par_nom.to_a

  private

  def reglages_communs
    {
      statuts: PlaybookPage::STATUSES.map { { cle: _1, libelle: t("playbook.statuts.#{_1}") } },
      membres: membres.map { personne(_1) }
    }
  end

  def texte_riche(rich)
    { editable: source_editable_avec_pieces?(rich), source_html: source_editable_avec_pieces?(rich) ? source_html_avec_pieces(rich) : nil }
  end

  def personne(u) = { id: u.id, nom: u.full_name.presence || u.display_name }
end
