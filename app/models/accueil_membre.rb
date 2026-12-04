# v2 : l'accueil de l'Espace Membre (« l'accueil vivant », refonte « forêt
# comestible »), comme l'écran My Semisto (`MySemisto::DashboardController#show`
# et sa vue `my_semisto/dashboard/show`).
#
# Aucune règle n'est réécrite ici : tout vient des objets de la v1.
#   · les données de la personne : `MySemisto::Home` (moment, strates, racines,
#     billets, mercis, nouveaux visages), `MySemisto::Herbarium` (le bandeau de
#     l'herbier), `WelcomeQuest`, `Poll.awaiting`, `MySemisto::NouvellesDuMois` ;
#   · les phrases qui dépendent des données (compte à rebours, heures, détail
#     d'une strate, « Samedi, on se retrouve pour… ») sont celles des helpers de
#     l'écran v1 (`MySemistoHomeHelper`), dans les clés i18n de la v1 ;
#   · les visages ne montrent que des membres visibles dans l'annuaire, comme la
#     v1 (`MySemisto::Home#newcomers`, `#participants_by_project`).
# La commande pépinière n'y figure pas : la v1 la tait tant que la pépinière est
# gelée (`Nursery::Gel`), ce qui est le cas.
#
# Les liens vers un écran pas encore porté en v2 mènent au portail v1 (/my/…),
# comme `frontend/src/lib/v1.ts`. Rien ne s'écrit ici.
class AccueilMembre
  include MySemistoHelper
  include MySemistoHomeHelper

  attr_reader :user, :member

  def initialize(user, now: Time.current, moment: nil, impersonation: false)
    @user = user
    @impersonation = impersonation
    @member = user.member
    @now = now
    @moment = moment || MySemisto::Home.moment(now)
  end

  # Pas de fiche membre (compte IA, compte d'équipe sans adhésion) : rien à montrer.
  def introuvable? = member.nil?

  def impersonation? = @impersonation

  def home
    @home ||= MySemisto::Home.new(member, activities: MySemisto::AccessibleActivities.for(member).all, today: @now.to_date, now: @now)
  end

  def as_json(*)
    {
      moment: @moment.to_s,
      scene: scene,
      billets: billets,
      sondages: sondages,
      # Comme la v1 (`DashboardController#show`), une prise d'identité ne voit ni
      # l'invitation à l'annuaire ni la quête : ce sont des gestes du membre.
      invitation_annuaire: !impersonation? && member.directory_invite?,
      # `DashboardController#redirect_holder_home` : un porteur de jardin qui
      # n'est pas membre de l'association va sur ses designs (sauf en prise d'identité).
      vers_designs: !impersonation? && !member.asbl_member? && member.design_holder?,
      quete: impersonation? ? nil : quete,
      activites: entree_activites?,
      herbier: herbier,
      bocal: bocal,
      mercis: mercis,
      nouvelles: nouvelles,
      nouveaux: home.newcomers.map { visage(_1).merge(ville: _1.city.presence) }
    }
  end

  private

  # Les helpers v1 parlent `t` et `l` comme une vue.
  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)

  def today = @now.to_date

  # ── La scène ─────────────────────────────────────────────────────────────
  def scene
    racines = home.root
    premier = home.tickets.first
    {
      date: l(today, format: "%A %-d %B").capitalize,
      salut: t("my_semisto.home.greeting.#{@moment}", name: my_semisto_first_name(member)),
      saison: t("my_semisto.home.seasons.m#{today.month}"),
      prochain: (my_semisto_home_next_line(premier) if premier&.starts_at && premier.starts_at.to_date <= today + 7),
      strates: home.strates.map { |s| { cle: s.key.to_s, nom: t("my_semisto.home.strates.#{s.key}.name"), detail: my_semisto_home_strate_detail(s), lien: lien_strate(s) } },
      heures_de_jour: MySemisto::Home::DAYLIGHT_HOURS,
      mois: today.month,
      etoiles: @moment == :nuit ? my_semisto_home_stars : [],
      racines: {
        principal: racines.since ? t("my_semisto.home.roots.since", date: l(racines.since, format: "%B %Y")) : t("my_semisto.home.roots.member"),
        details: [ (t("my_semisto.home.roots.effectif") if racines.effectif), (t("my_semisto.home.roots.charter") if racines.charter), racines.city ].compact,
        carte: member.asbl_member?
      }
    }
  end

  # Comme `my_semisto_home_strate_path` : ce qui fait pousser chaque strate.
  def lien_strate(strate)
    case strate.key
    when :canopee then formateur? ? "/my/trainer" : "/app/member/notebooks"
    when :arbustes then "/my/missions"
    when :herbacees then "/my/herbarium"
    else "/my/academy"
    end
  end

  def formateur?
    return @formateur if defined?(@formateur)
    @formateur = MySemisto::TrainerActivities.for(member).any?
  end

  # « Toutes mes activités » et le bouton de l'herbier vide : pour les
  # participant·es (`my_semisto_trainings_entry?`).
  def entree_activites? = !formateur? || MySemisto::AccessibleActivities.for(member).beyond_training_any?

  # ── Ce qui t'attend ──────────────────────────────────────────────────────
  def billets
    home.tickets.map do |ticket|
      activite = ticket.activity
      jour = (ticket.starts_at || activite.academy_first_day)&.to_date
      {
        activite_id: activite.id,
        nom: activite.name,
        jour: jour&.iso8601,
        heures: my_semisto_home_hours(ticket),
        lieu: ticket.place,
        visages: ticket.faces.map { visage(_1) },
        autres: ticket.others,
        inscrits: ticket.faces.size + ticket.others,
        compte_a_rebours: my_semisto_home_countdown(ticket),
        lien: "/my/academy/#{activite.id}"
      }
    end
  end

  def sondages
    Poll.awaiting(member).map do |poll|
      { id: poll.id, titre: poll.title, jusqu_au: poll.closes_on&.iso8601, lien: Rails.application.routes.url_helpers.public_poll_path(poll.token) }
    end
  end

  # La quête du Welcome Day, pour un membre de l'association : en cours, ou
  # gagnée depuis moins de quatorze jours (`missions/_quest`).
  def quete
    return nil unless member.asbl_member?
    quest = WelcomeQuest.new(member)
    badge = quest.badge
    return { etat: "gagnee" } if badge && badge.awarded_at > 14.days.ago(@now)
    return nil if badge

    liens = { "profile" => "/my/profile", "interest" => "/my/missions" }
    {
      etat: "en_cours",
      faits: quest.done_count,
      total: WelcomeQuest::STEPS.size,
      pas: WelcomeQuest::STEPS.map do |pas|
        {
          cle: pas,
          titre: t("missions.quest.steps.#{pas}.title"),
          aide: t("missions.quest.steps.#{pas}.hint"),
          fait: quest.done?(pas),
          action: (liens[pas] && { libelle: t("missions.quest.steps.#{pas}.cta"), lien: liens[pas] })
        }
      end
    }
  end

  # ── Mon herbier ──────────────────────────────────────────────────────────
  def herbier
    herbarium = home.herbarium
    return { vide: true, tampons: [] } if herbarium.empty?

    tampons = herbarium.strip.map do |stamp|
      date = l(stamp.on, format: stamp.to_collect && stamp.year != today.year ? "%-d %B %Y" : "%-d %B")
      {
        cle: stamp.key,
        pole: stamp.pole.to_s,
        titre: stamp.title,
        date: stamp.to_collect ? t("my_semisto.herbarium.collect_on", date: date) : date,
        annee: stamp.year,
        plante: stamp.plant,
        inclinaison: stamp.tilt,
        a_cueillir: stamp.to_collect,
        lien: stamp.href && "/my#{stamp.href}"
      }
    end
    { vide: false, tampons: tampons }
  end

  # ── Le bocal de Semos ────────────────────────────────────────────────────
  def bocal
    return { ouvert: false } unless Semos::Wallet.hub_for(member).present?
    wallet = SemosAccount.wallet_of(member)
    return { ouvert: true, portefeuille: false } unless wallet

    {
      ouvert: true,
      portefeuille: true,
      solde_cents: wallet.balance_cents,
      graines: my_semisto_home_seeds(wallet.balance_cents),
      lignes: Semos::Wallet.statement(wallet).first(2).map { { libelle: [ _1.label, _1.detail.presence ].compact.join(" · "), montant_cents: _1.amount_cents } }
    }
  end

  # ── Les mercis de la semaine ─────────────────────────────────────────────
  def mercis
    home.thanks.map do |merci|
      {
        de: visage(merci.from),
        # La v1 ne montre du destinataire que son prénom : il peut ne pas figurer
        # dans l'annuaire, son nom complet et sa photo ne sortent donc pas.
        a: merci.to.id == member.id ? nil : { prenom: my_semisto_first_name(merci.to) },
        note: merci.note,
        mission: { id: merci.href_mission.id, titre: merci.href_mission.title, lien: "/my/missions/#{merci.href_mission.id}" }
      }
    end
  end

  # ── Les nouvelles du mois ────────────────────────────────────────────────
  def nouvelles
    recording = MySemisto::NouvellesDuMois.pour(member)
    return nil unless recording
    {
      recording_id: recording.id,
      titre: recording.title,
      par: t("accueils.membre.nouvelles.par", date: l(recording.created_at.to_date, format: "%-d %B %Y"), auteur: recording.creator&.display_name),
      corps_html: recording.recordable.body.to_s,
      longue: MySemisto::NouvellesDuMois.longue?(recording),
      lien: "/my/news/#{recording.id}"
    }
  end

  # Un visage : son prénom, ses initiales sur sa couleur stable, sa photo.
  def visage(m)
    {
      id: m.id,
      nom: m.name,
      prenom: my_semisto_first_name(m),
      initiales: my_semisto_initials(m),
      couleur: my_semisto_avatar_color(m),
      avatar_url: m.avatar_image.attached? ? Rails.application.routes.url_helpers.rails_blob_path(m.avatar_image, only_path: true) : nil,
      # La fiche n'existe que pour un membre de l'annuaire (la v1 répond 404).
      lien: m.visible_in_directory? ? "/app/member/directory/#{m.id}" : nil
    }
  end
end
