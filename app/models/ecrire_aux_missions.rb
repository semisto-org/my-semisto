# v2 : deux écrans personnels des Food Forest Heroes, en données pour React.
#
# - « Proposer une mission » (v1 `MySemisto::MissionProposalsController#new`
#   et `#create`) : un membre propose une idée (titre, description, chantier,
#   durée, hub s'il en a plusieurs) ; elle part en « Proposée », les admins du
#   hub sont prévenus par e-mail (`MissionMailer.proposal`), comme en v1.
# - « Mon positionnement » (v1 `MySemisto::HeroProfileController`) : le
#   questionnaire du Welcome Day (`HeroProfile`) et les alertes des nouvelles
#   missions de ses chantiers.
#
# Aucune règle n'est réécrite : les hubs (`Mission.hub_ids_for`), les champs
# admis (`Mission::PROPOSAL_ATTRIBUTES`), les choix et la limite de chantiers
# (`HeroProfile`) sont ceux de la v1, ses phrases ses clés i18n.
class EcrireAuxMissions
  attr_reader :member

  def initialize(member)
    @member = member
  end

  # Les phrases du questionnaire v1 (`hero_profile/show`), servies telles quelles.
  TEXTES = %w[intro location location_placeholder profession attracted contributions contributions_placeholder message alerts submit].freeze

  def hub_ids = @hub_ids ||= Mission.hub_ids_for(member)

  # ── Proposer une mission ────────────────────────────────────────────────
  def formulaire_idee
    {
      hubs: hub_ids.size > 1 ? Hub.where(id: hub_ids).order(:name).map { { id: _1.id, nom: _1.name } } : [],
      chantiers: Mission::CATEGORIES.map { { cle: _1, libelle: t("missions.categories.#{_1}") } },
      durees: Mission::DURATION_KINDS.map { { cle: _1, libelle: t("missions.form.duration_kinds.#{_1}") } },
      intro: t("missions.proposals.form_intro")
    }
  end

  # Rend la mission enregistrée, ou ses erreurs (`errors.any?`). Un hub hors
  # des siens retombe sur le premier, comme `chosen_hub_id` en v1.
  def proposer(attrs, hub_id:)
    wanted = hub_id.to_i
    mission = Mission.new(attrs.slice(*Mission::PROPOSAL_ATTRIBUTES.map(&:to_s)).merge(
      hub_id: hub_ids.include?(wanted) ? wanted : hub_ids.first,
      created_by: member, status: "proposed", proposed_at: Time.current
    ))
    MissionMailer.proposal(mission).deliver_later if mission.save
    mission
  end

  # ── Mon positionnement ──────────────────────────────────────────────────
  def positionnement(lecture_seule: false)
    profile = HeroProfile.new(member)
    {
      path: profile.path,
      chantiers: profile.chantiers,
      time: profile.time,
      duration: profile.duration,
      **HeroProfile::TEXTS.to_h { [ _1.to_sym, profile.text(_1) ] },
      hero_alerts: member.hero_alerts?,
      max_chantiers: HeroProfile::MAX_CHANTIERS,
      text_limit: HeroProfile::TEXT_LIMIT,
      lecture_seule: lecture_seule,
      textes: TEXTES.to_h { [ _1, t("missions.positioning.#{_1}") ] }.merge(
        %w[path chantiers time duration].to_h { [ "#{_1}_label", t("missions.positioning.#{_1}.label") ] },
        chantiers_hint: t("missions.positioning.chantiers.hint")
      ),
      choix: {
        paths: choix(HeroProfile::PATHS, "missions.positioning.path"),
        chantiers: HeroProfile::CHANTIERS.map { { cle: _1, libelle: _1 == "other" ? t("missions.positioning.chantiers.other") : t("missions.categories.#{_1}") } },
        times: choix(HeroProfile::TIMES, "missions.positioning.time"),
        durations: choix(HeroProfile::DURATIONS, "missions.positioning.duration")
      }
    }
  end

  # Rend false quand on dépasse le nombre de chantiers : rien n'est écrit.
  def positionner!(params, hero_alerts:)
    profile = HeroProfile.new(member)
    return false unless profile.assign(params)

    Member.transaction do
      profile.save!
      member.update!(hero_alerts: hero_alerts) unless hero_alerts.nil?
    end
    true
  end

  private

  def choix(keys, reach) = keys.map { { cle: _1, libelle: t("#{reach}.#{_1}") } }
  def t(...) = I18n.t(...)
end
