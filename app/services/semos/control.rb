module Semos
  # LE CONTRÔLE NOCTURNE (epic #826, D7, P14, P55, ISC-1610).
  #
  #   Semos::Control.run!(on: Date.current)   # avant l'émission, chaque nuit
  #
  # Les heures « Semos » se déclarent sans validation préalable (charte,
  # article 4). Chaque nuit, avant que l'émission ne les crédite, le contrôle
  # relit les lignes qu'elle s'apprête à créditer et applique trois RÈGLES FIXES,
  # lisibles par tous :
  #   - plus de 12 h pointées par la personne dans la journée (toutes heures
  #     confondues, facturables comprises, tous projets) ;
  #   - plus de 60 h dans la semaine (du lundi au dimanche) ;
  #   - la même ligne deux fois (même projet, même jour, mêmes heures, même
  #     description) : la seconde est signalée.
  # Il revérifie aussi la chaîne du registre (`Semos::Ledger.verify_chain`).
  #
  # Ce qu'il fait d'une ligne signalée : il la RETIENT (un `SemosFlag` en
  # attente ; l'émission la saute), il prévient la personne (sa ligne attend une
  # relecture, rien n'est décidé) et le groupe de pilotage — les personnes qui
  # ont le droit Finances du hub. Jamais de correction automatique, jamais de
  # reprise d'un crédit déjà parti (D7). Une personne qui corrige elle-même son
  # pointage voit le signalement levé la nuit suivante.
  #
  # Pourquoi des règles et pas une IA (P55) : un·e bénévole accusé·e à tort est
  # le risque n°1. Une règle se lit, se discute et ne tombe pas en panne.
  class Control
    DAY_MAX_HOURS = 12
    WEEK_MAX_HOURS = 60

    Result = Data.define(:flagged, :lifted, :chain_ok) do
      def self.empty = new(flagged: 0, lifted: 0, chain_ok: true)
      def +(other) = Result.new(flagged: flagged + other.flagged, lifted: lifted + other.lifted, chain_ok: chain_ok && other.chain_ok)
    end

    LOCK_KEY = 0x5E30A

    class << self
      def run!(on: Date.current)
        chain = Ledger.verify_chain
        SemosPolicy.distinct.pluck(:hub_id).sum(Result.empty) do |hub_id|
          new(Hub.find(hub_id), on: on, chain: chain).run!
        end
      end
    end

    attr_reader :hub, :on

    def initialize(hub, on: Date.current, chain: nil)
      @hub = hub
      @on = on
      @chain = chain
    end

    def run!
      return Result.empty unless hub.semos_policies.where(effective_from: ..on).exists?

      fresh = []
      lifted = 0
      SemosFlag.transaction do
        SemosFlag.connection.execute("SELECT pg_advisory_xact_lock(#{LOCK_KEY}, #{hub.id.to_i})")
        chain.ok? ? lift_chain_alert! : fresh << alert_chain!
        found = violations
        lifted = lift!(found)
        found.each { |(sheet, kind), values| fresh << flag!(sheet, kind, values) }
      end
      fresh.compact!
      notify(fresh)
      Result.new(flagged: fresh.size, lifted: lifted, chain_ok: chain.ok?)
    end

    private

    def chain = @chain ||= Ledger.verify_chain

    # Les lignes que l'émission créditerait cette nuit.
    def candidates = @candidates ||= Emission.new(hub, on: on).to_credit

    # { [ligne, sorte] => valeurs mises en forme } pour chaque règle dépassée.
    def violations
      return {} if candidates.empty?
      found = {}
      days, weeks = totals
      candidates.each do |sheet|
        day = days[[ sheet.user_id, sheet.worked_on ]]
        if day > DAY_MAX_HOURS
          found[[ sheet, "day_total" ]] = { hours: hours_text(day), date: Semos.date(sheet.worked_on), max: DAY_MAX_HOURS.to_s }
        end
        week = weeks[[ sheet.user_id, sheet.worked_on.beginning_of_week ]]
        if week > WEEK_MAX_HOURS
          found[[ sheet, "week_total" ]] = { hours: hours_text(week), week: Semos.date(sheet.worked_on.beginning_of_week),
                                              max: WEEK_MAX_HOURS.to_s }
        end
      end
      duplicates.each { |sheet, first| found[[ sheet, "duplicate" ]] = { date: Semos.date(first.worked_on), hours: hours_text(first.hours), project: first.recording&.bucket&.name.to_s } }
      beyond_envelopes.each { |sheet, values| found[[ sheet, "mission_envelope" ]] = values }
      found
    end

    # Les heures de chaque personne par jour et par semaine, toutes lignes
    # actives confondues (facturables comprises, tous projets).
    def totals
      users = candidates.map(&:user_id).uniq
      from = candidates.map(&:worked_on).min.beginning_of_week
      to = candidates.map(&:worked_on).max.end_of_week
      rows = Timesheet.where(id: Recording.active.where(recordable_type: "Timesheet").select(:recordable_id),
                             user_id: users, worked_on: from..to).pluck(:user_id, :worked_on, :hours)
      days = Hash.new(0)
      weeks = Hash.new(0)
      rows.each do |user_id, date, hours|
        days[[ user_id, date ]] += hours
        weeks[[ user_id, date.beginning_of_week ]] += hours
      end
      [ days, weeks ]
    end

    # La même ligne deux fois : la plus ancienne passe, les suivantes sont
    # signalées.
    def duplicates
      users = candidates.map(&:user_id).uniq
      dates = candidates.map(&:worked_on).uniq
      siblings = Timesheet.where(id: Recording.active.where(recordable_type: "Timesheet", bucket_id: hub.projects.select(:id)).select(:recordable_id),
                                 user_id: users, worked_on: dates, billable: false).includes(recording: :bucket).order(:id)
      groups = siblings.group_by { [ _1.user_id, _1.recording&.bucket_id, _1.worked_on, _1.hours.to_d, _1.description.to_s.squish.downcase ] }
      ids = candidates.map(&:id).to_set
      groups.values.flat_map { |list| list.drop(1).select { ids.include?(_1.id) }.map { [ _1, list.first ] } }
    end

    # 2026-11-04 — Food Forest Heroes : l'ENVELOPPE d'heures d'une mission (le
    # mois pour un rôle, le total pour une mission ponctuelle), partagée entre
    # ses Heroes. Les heures s'additionnent dans l'ordre où elles ont été
    # données ; celles qui la dépassent attendent le « ok » du référent. Elles
    # restent créditées ensuite : rien ne se perd, l'enveloppe ouvre un
    # dialogue, pas un plafond.
    def beyond_envelopes
      ids = candidates.map(&:id).to_set
      buckets = candidates.filter_map { _1.recording&.bucket_id }.uniq
      Mission.where(hub_id: hub.id, project_id: buckets).where("hours_envelope IS NOT NULL OR envelope_before_raise IS NOT NULL").flat_map do |mission|
        envelope_usage(mission).filter_map do |sheet, used|
          envelope = mission.envelope_for(sheet.user_id)
          next unless envelope && used > envelope && ids.include?(sheet.id)
          # `mission_id` et `limit` : de quoi décider plus tard si le signalement
          # peut se lever (`envelope_liftable?`).
          [ sheet, { mission: mission.title, envelope: hours_text(envelope), period: envelope_period_text(mission, sheet.worked_on),
                     mission_id: mission.id, limit: envelope.to_s } ]
        end
      end
    end

    # Chaque ligne de la mission, avec les heures cumulées de sa période
    # jusqu'à elle comprise (dans l'ordre où elles ont été données).
    def envelope_usage(mission)
      @envelope_usage ||= {}
      @envelope_usage[mission.id] ||= mission.contributions.sheets.group_by { |s| mission.envelope_period_for(s.worked_on)&.first }.flat_map do |_period, list|
        used = 0
        list.map { |sheet| [ sheet, used += sheet.hours ] }
      end
    end

    # Un signalement neuf, ou rouvert quand une ligne validée a grossi depuis.
    # nil quand rien ne change.
    def flag!(sheet, kind, values)
      existing = SemosFlag.find_by(timesheet_id: sheet.id, kind: kind)
      if existing.nil?
        SemosFlag.create!(hub: hub, timesheet: sheet, user_id: sheet.user_id, kind: kind, worked_on: sheet.worked_on,
                          hours: sheet.hours, data: values)
      elsif existing.status == "lifted" || (existing.status == "cleared" && sheet.hours > existing.hours)
        existing.update!(status: "pending", hours: sheet.hours, worked_on: sheet.worked_on, data: values,
                         reviewed_by: nil, reviewed_at: nil, review_note: nil)
        existing
      end
    end

    # Les signalements en attente dont la règle ne s'applique plus se lèvent :
    # la personne a corrigé son pointage (heures réduites, doublon retiré,
    # ligne repassée en « Facturable » ou mise à la corbeille). Ce qui reste dû
    # est crédité cette nuit.
    #
    # Un dépassement d'enveloppe est plus strict (revue de sécurité de #206,
    # `envelope_liftable?`) : seule sa ligne, ou l'agrandissement d'une AUTRE
    # personne, le lève. Celle qui agrandit (ou retire) l'enveloppe voit ses
    # propres heures mesurées contre l'enveloppe d'avant (`Mission#envelope_for`) :
    # son signalement tient, et une ligne retirée puis repointée est signalée
    # à nouveau.
    def lift!(found)
      keys = found.keys.to_set { |sheet, kind| [ sheet.id, kind ] }
      SemosFlag.pending.where(hub_id: hub.id).where.not(timesheet_id: nil).includes(:timesheet).to_a.count do |flag|
        next false if keys.include?([ flag.timesheet_id, flag.kind ])
        next false if flag.kind == "mission_envelope" && !envelope_liftable?(flag)
        flag.update!(status: "lifted")
      end
    end

    # Un dépassement d'enveloppe ne se lève que pour deux raisons :
    #   (a) sa ligne a changé : retirée, supprimée, passée en « Facturable »,
    #       ou réduite jusqu'à rentrer dans l'enveloppe de la personne ;
    #   (b) l'enveloppe de la personne a grandi, par l'agrandissement d'une
    #       AUTRE personne, et la ligne y rentre.
    # Rien d'autre au niveau de la mission ne la lève (projet relié ailleurs,
    # durée changée, enveloppe retirée par la personne elle-même...) :
    # quelqu'un d'autre la valide (`SemosFlag#clear!`).
    def envelope_liftable?(flag)
      sheet = flag.timesheet
      return true if sheet.nil? || candidates.none? { _1.id == sheet.id }

      mission = envelope_mission(flag, sheet)
      used = mission && envelope_usage(mission).find { |s, _| s.id == sheet.id }&.last
      return false if used.nil?

      at_flag = flag_limit(flag)
      reduced = flag.hours.present? && sheet.hours < flag.hours
      envelope = mission.envelope_for(sheet.user_id)
      # Un signalement d'avant `mission_id` retrouve sa mission par le projet,
      # qui n'est pas unique (une seconde mission sans enveloppe sur le même
      # projet) : il ne se lève jamais parce que l'enveloppe a grandi, et une
      # ligne réduite doit rentrer dans l'enveloppe du signalement elle-même.
      if flag.data["mission_id"].nil?
        limit = [ envelope, at_flag ].compact.min
        return reduced && at_flag.present? && used <= limit
      end
      return false unless envelope.nil? || used <= envelope
      grown = envelope.nil? || (at_flag && envelope > at_flag)
      reduced || grown
    end

    def envelope_mission(flag, sheet)
      missions = Mission.where(hub_id: hub.id)
      return missions.find_by(id: flag.data["mission_id"]) if flag.data["mission_id"]
      missions.find_by(project_id: sheet.recording&.bucket_id)
    end

    # L'enveloppe de la personne au moment du signalement (« 4,5 » dans les
    # signalements d'avant `limit`).
    def flag_limit(flag)
      raw = flag.data["limit"].presence || flag.data["envelope"].to_s.tr(",", ".").presence
      raw&.to_d
    end

    # La chaîne se vérifie à nouveau (quelqu'un a remis la base d'aplomb) :
    # l'alerte se lève d'elle-même.
    def lift_chain_alert!
      SemosFlag.pending.where(hub_id: hub.id, kind: "chain_broken").update_all(status: "lifted", updated_at: Time.current)
    end

    def alert_chain!
      return nil if SemosFlag.pending.exists?(hub_id: hub.id, kind: "chain_broken")
      SemosFlag.create!(hub: hub, kind: "chain_broken",
                        data: { sequence: chain.broken_at.to_s, why: chain.reason.to_s })
    end

    def notify(flags)
      return if flags.empty?
      flags.reject(&:chain?).group_by(&:user).each do |user, list|
        member = user&.member
        next if member.nil? || member.email.blank?
        MySemistoMailer.semos_flagged(member: member, flag_ids: list.map(&:id)).deliver_later
      end
      envelope, others = flags.partition { _1.kind == "mission_envelope" }
      to_finance = Hash.new { |h, k| h[k] = [] }
      to_admins = Hash.new { |h, k| h[k] = [] }
      others.each { |flag| route(flag, to_finance, to_admins) }
      envelope_missions(envelope).each do |mission, list|
        referent = mission.referent
        list.each do |flag|
          if referent&.email.present? && !flag.owner_ids.include?(referent.user&.id)
            to_admins[[ mission, [ referent.email ] ]] << flag # le référent, comme avant
          elsif referent.nil? && (admins = flag.other_hub_admins).any?
            to_admins[[ mission, admins.map(&:email_address) ]] << flag
          else
            route(flag, to_finance, to_admins, mission: mission)
          end
        end
      end
      to_finance.each { |reviewer, list| SemosMailer.flags_to_review(user: reviewer, hub: hub, flag_ids: list.map(&:id)).deliver_later }
      to_admins.each do |(mission, emails), list|
        if mission
          MissionMailer.envelope_to_review(mission, list.map(&:id), to: emails).deliver_later
        else
          User.where(email_address: emails).each { SemosMailer.flags_to_review(user: _1, hub: hub, flag_ids: list.map(&:id), fallback: true).deliver_later }
        end
      end
    end

    # Personne ne relit ses propres heures : on ne les lui demande pas. Le
    # signalement va au groupe de pilotage sans la personne ; s'il n'y a
    # personne d'autre, aux admins du hub sans elle (depuis la mission pour
    # un dépassement d'enveloppe, où ils peuvent dire ok).
    def route(flag, to_finance, to_admins, mission: nil)
      if (finance = flag.other_finance_reviewers).any?
        finance.each { to_finance[_1] << flag }
      elsif (admins = flag.other_hub_admins).any?
        to_admins[[ mission, admins.map(&:email_address).sort ]] << flag
      end
    end

    def envelope_period_text(mission, date)
      return I18n.t("missions.envelope.period_total") unless mission.role?
      I18n.t("missions.envelope.period_month", month: I18n.l(date, format: "%B %Y"))
    end

    def envelope_missions(flags)
      return {} if flags.empty?
      by_project = flags.group_by { _1.timesheet&.recording&.bucket_id }
      Mission.where(project_id: by_project.keys.compact).to_h { [ _1, by_project[_1.project_id] ] }
    end

    def hours_text(hours) = ActiveSupport::NumberHelper.number_to_rounded(hours, precision: 2, strip_insignificant_zeros: true, separator: ",")
  end
end
