# v2 : les trois volets de réglage de Semisto Experience dans l'Academy, comme
# les écrans v1 `Academio::ExperienceTrainersController#index`,
# `Academio::ExperienceAgreementsController#show` et
# `Academio::ExperienceShareRulesController#index` : les formateur·rices
# invité·es (`GET /api/v1/my/academy/experience/formateurs`), la convention
# versionnée (`…/convention`) et la répartition datée (`…/repartition`). Les
# gestes passent par les routes de la lentille déjà là
# (`/academio/experience_trainers`, `/academio/experience_agreements`,
# `/academio/experience_share_rules`).
module AcademyExperienceReglagesResource
  # Les onglets de l'Academy et les volets d'Experience, communs aux trois pages.
  module Volets
    def self.included(base)
      base.attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
      base.attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets }
      base.attribute(:volets) { |_| AcademyExperienceResource.volets }
    end
  end

  def self.adhesion(etat)
    { cle: etat.to_s, libelle: I18n.t("academio.experience.trainers.#{etat == :none ? 'not_member' : etat}") }
  end

  def self.jour(temps) = temps&.in_time_zone&.to_date&.iso8601

  # `liens` : l'URL publique de chaque formateur·rice (id => url), calculée par
  # le contrôleur qui connaît l'hôte de la requête.
  Formateurs = Struct.new(:formateurs, :candidats, :liens, :lien_public)
  Convention = Struct.new(:en_vigueur, :versions)
  Repartition = Struct.new(:en_vigueur, :regles, :projets)

  class FormateursResource
    include Alba::Resource
    include Volets

    root_key :academy_experience_formateurs

    attribute :formateurs do |p|
      p.formateurs.map do |t|
        vivantes = t.experience_proposals.count { |x| x.status.in?(%w[submitted selected]) }
        {
          id: t.id, nom: t.name, email: t.email.presence,
          adhesion: AcademyExperienceReglagesResource.adhesion(t.membership_state),
          propositions: vivantes,
          propositions_libelle: vivantes.positive? ? I18n.t("academio.experience.proposals.count", count: vivantes) : nil,
          invitation_envoyee_le: AcademyExperienceReglagesResource.jour(t.invitation_sent_at),
          lien: p.liens[t.id]
        }
      end
    end

    attribute(:candidats) { |p| p.candidats.map { |c| { id: c.id, nom: c.display_name } } }
    # La page publique à diffuser (2026-12-22) : on y demande son lien personnel.
    attribute(:lien_public) { |p| p.lien_public }
  end

  class ConventionResource
    include Alba::Resource
    include Volets

    root_key :academy_experience_convention

    attribute :en_vigueur do |p|
      a = p.en_vigueur
      a && { version: a.version, depuis: AcademyExperienceReglagesResource.jour(a.created_at), corps_html: HtmlRiche.assaini(a.body) } # durcissement : HTML passé au crible
    end

    attribute :versions do |p|
      p.versions.map { |v| { version: v.version, date: AcademyExperienceReglagesResource.jour(v.created_at), par: v.published_by&.display_name } }
    end
  end

  class RepartitionResource
    include Alba::Resource
    include Volets

    root_key :academy_experience_repartition

    attribute :en_vigueur do |p|
      r = p.en_vigueur
      r && { libelle: r.label, depuis: r.effective_from.iso8601, pot: r.pot_project&.name || I18n.t("experience_statement.no_pot") }
    end

    # Le formulaire, comme en v1 : aujourd'hui, 70 / 20 / 10, le pot en vigueur.
    attribute :modele do |p|
      { depuis: Date.current.iso8601, formateur: 70, pole: 20, projet: 10, pot_id: p.en_vigueur&.pot_project_id }
    end

    attribute(:projets) { |p| p.projets.map { |x| { id: x.id, nom: x.name } } }
    attribute(:sans_pot) { |_| I18n.t("experience_statement.no_pot") }

    attribute :historique do |p|
      p.regles.map { |r| { id: r.id, libelle: r.label, depuis: r.effective_from.iso8601, pot: r.pot_project&.name } }
    end
  end
end
