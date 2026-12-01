module Semos
  # L'ÉMISSION NOCTURNE (epic #826 phase 4, D7, D37, ISC-1603).
  #
  #   Semos::Emission.run!(on: Date.current)   # toutes les heures « Semos » à créditer
  #   Semos::Emission.pending_for(wallet)      # ce que la prochaine nuit créditera
  #
  # Une heure pointée en « Semos » (le choix du pointage, `billable = false`,
  # D37) est une heure DONNÉE : chaque nuit, elle devient 1 Semos sur le
  # portefeuille de la personne qui l'a pointée. Sans validation préalable
  # (charte, article 4) : le crédit part la nuit qui suit la saisie.
  #
  # Ce qui émet — tout doit être vrai :
  #   - la ligne est active (ni à la corbeille, ni purgée) et « Semos » ;
  #   - elle est pointée sur un projet d'un hub où les Semos sont ouverts, et
  #     c'est le hub du portefeuille (une règle par hub, D9 : les heures données
  #     ailleurs ne créent pas de Semos ici) ;
  #   - elle est datée entre l'ouverture des Semos du hub et aujourd'hui. Les
  #     heures d'avant l'ouverture relèvent de l'historique reconnu (phase 8),
  #     pas de l'émission ; une heure datée de demain attend demain ;
  #   - la personne a un portefeuille actif. Les heures données avant
  #     l'activation sont créditées la nuit qui suit l'activation.
  #
  # LE REGISTRE SUIT LE POINTAGE, SANS JAMAIS LE RÉÉCRIRE (D7, D12). Une ligne
  # déjà créditée qu'on corrige (2 h devenues 3 h), qu'on repasse en
  # « Facturable » ou qu'on met à la corbeille : la nuit suivante contre-passe
  # le crédit — une ligne visible dans l'historique — et, s'il y a lieu, crédite
  # le bon montant. Jamais de reprise silencieuse, jamais de double crédit :
  # une ligne d'heures porte au plus UN crédit vivant (non contre-passé).
  #
  # LE CONTRÔLE NOCTURNE PASSE AVANT (D7, ISC-1610). Une ligne qu'il a signalée
  # attend la relecture du groupe de pilotage : elle n'est ni créditée, ni
  # corrigée, ni retirée tant que le signalement tient (`SemosFlag::HOLDING`).
  # Jamais de reprise : un crédit déjà parti reste tel quel. Si le contrôle n'a
  # pas tourné, l'émission crédite quand même (fail-open, décidé en D7).
  class Emission
    Result = Data.define(:granted, :corrected, :withdrawn, :failed) do
      def self.empty = new(granted: 0, corrected: 0, withdrawn: 0, failed: 0)
      def self.one(field) = empty.with(field => 1)

      def +(other)
        Result.new(granted: granted + other.granted, corrected: corrected + other.corrected,
                   withdrawn: withdrawn + other.withdrawn, failed: failed + other.failed)
      end
    end

    # Un seul passage à la fois, pour tout Terranova : deux nuits lancées
    # ensemble créditeraient deux fois la même ligne.
    LOCK_KEY = 0x5E306

    class << self
      def run!(on: Date.current)
        SemosPolicy.distinct.pluck(:hub_id).sum(Result.empty) do |hub_id|
          new(Hub.find(hub_id), on: on).run!
        end
      end

      # Les heures qui seront créditées la nuit prochaine (centi-Semos).
      def pending_for(wallet, on: Date.current)
        return 0 unless wallet&.active?
        new(wallet.hub, on: on).pending_for(wallet)
      end

      # Les heures retenues par un signalement du contrôle qui attend sa relecture
      # (centi-Semos). Une ligne écartée n'y est plus : la personne a reçu le mot.
      def held_for(wallet, on: Date.current)
        return 0 unless wallet&.active?
        new(wallet.hub, on: on).held_for(wallet)
      end

      # 1 heure = 1 Semos, au centième.
      def amount_for(timesheet) = (timesheet.hours.to_d * 100).round.to_i
    end

    attr_reader :hub, :on

    def initialize(hub, on: Date.current)
      @hub = hub
      @on = on
    end

    def run!
      return Result.empty unless opened_on

      SemosEntry.transaction do
        SemosEntry.connection.execute("SELECT pg_advisory_xact_lock(#{LOCK_KEY}, #{hub.id.to_i})")
        result = Result.empty
        sheets = eligible_by_wallet
        live = live_grants

        live.each_value do |grant|
          next if held.include?(grant.source_id)
          sheet = grant.source
          wallet = grant.credit_account
          still_due = sheet && sheets[wallet.id]&.include?(sheet)
          next if still_due && grant.amount_cents == self.class.amount_for(sheet)

          result += safely do
            withdraw!(grant)
            still_due ? grant!(wallet, sheet, corrected: true) : Result.one(:withdrawn)
          end
        end

        sheets.each do |wallet_id, wallet_sheets|
          wallet = wallets.fetch(wallet_id)
          next unless wallet.active?
          wallet_sheets.each do |sheet|
            next if live.key?(sheet.id) || held.include?(sheet.id)
            result += safely { grant!(wallet, sheet) }
          end
        end
        result
      end
    end

    def pending_for(wallet)
      return 0 unless opened_on
      outstanding(eligible_by_wallet.fetch(wallet.id, []).reject { held.include?(_1.id) })
    end

    def held_for(wallet)
      return 0 unless opened_on
      reviewing = SemosFlag.pending.where(hub_id: hub.id).where.not(timesheet_id: nil).pluck(:timesheet_id).to_set
      outstanding(eligible_by_wallet.fetch(wallet.id, []).select { reviewing.include?(_1.id) })
    end

    # Les lignes que cette nuit créditerait ou corrigerait — ce que le contrôle
    # relit avant elle. Une ligne déjà créditée à son montant n'y est pas : le
    # contrôle ne revient jamais sur ce qui est parti.
    def to_credit
      return [] unless opened_on
      live = live_grants
      eligible_by_wallet.values.flatten.reject { |sheet| live[sheet.id]&.amount_cents == self.class.amount_for(sheet) }
    end

    private

    def outstanding(sheets)
      live = live_grants
      sheets.sum do |sheet|
        grant = live[sheet.id]
        amount = self.class.amount_for(sheet)
        grant ? amount - grant.amount_cents : amount
      end
    end

    # Les lignes retenues par un signalement du contrôle.
    def held
      @held ||= SemosFlag.holding.where(hub_id: hub.id).where.not(timesheet_id: nil).distinct.pluck(:timesheet_id).to_set
    end

    # La date d'ouverture des Semos du hub : sa toute première règle.
    def opened_on
      @opened_on ||= hub.semos_policies.minimum(:effective_from)&.then { |date| date <= on ? date : nil }
    end

    # Les portefeuilles du hub dont le membre a un compte Terranova (c'est le
    # compte qui pointe), indexés par id.
    def wallets
      @wallets ||= SemosAccount.wallets.open.where(hub: hub).includes(member: :user).index_by(&:id)
    end

    # Les lignes d'heures « Semos » du hub qui doivent porter un crédit,
    # groupées par portefeuille.
    def eligible_by_wallet
      @eligible_by_wallet ||= begin
        wallet_by_user = wallets.values.each_with_object({}) do |wallet, index|
          user = wallet.member&.user
          index[user.id] = wallet if user
        end
        recordings = Recording.active.where(recordable_type: "Timesheet", bucket_id: hub.projects.select(:id))
        sheets = Timesheet.where(id: recordings.select(:recordable_id), billable: false,
                                 user_id: wallet_by_user.keys, worked_on: opened_on..on)
                          .includes(recording: :bucket).order(:worked_on, :id)
        sheets.group_by { |sheet| wallet_by_user.fetch(sheet.user_id).id }
      end
    end

    # Les crédits d'heures encore vivants (non contre-passés) des portefeuilles
    # du hub, indexés par ligne d'heures.
    def live_grants
      @live_grants ||= SemosEntry.where(kind: "volunteer_grant", source_type: "Timesheet", credit_account_id: wallets.keys)
                                 .where.missing(:reversal)
                                 .includes(:credit_account, :source)
                                 .index_by(&:source_id)
    end

    def grant!(wallet, sheet, corrected: false)
      Ledger.post!(
        debit: SemosAccount.system!(hub, :emission), credit: wallet,
        amount_cents: self.class.amount_for(sheet), kind: "volunteer_grant", occurred_on: on,
        source: sheet, source_label: label_for(sheet), memo: label_for(sheet)
      )
      Result.one(corrected ? :corrected : :granted)
    end

    def withdraw!(grant)
      Ledger.reverse!(grant, occurred_on: on, memo: I18n.t("semos.emission.withdrawn", label: grant.source_label))
    end

    # « Jardin de l'école · 14 octobre · 2 h » : ce que le membre lit dans son
    # historique. Copié dans l'écriture, il survit à la purge de la ligne.
    def label_for(sheet)
      I18n.t("semos.emission.label", project: sheet.recording&.bucket&.name.to_s,
             date: Semos.date(sheet.worked_on, year: false), hours: ActiveSupport::NumberHelper.number_to_rounded(sheet.hours, precision: 2, strip_insignificant_zeros: true, separator: ","))
    end

    # Une ligne refusée par le registre n'arrête pas la nuit des autres ; elle
    # est journalisée et retentée la nuit suivante.
    def safely
      SemosEntry.transaction(requires_new: true) { yield }
    rescue Ledger::Error, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      Rails.logger.warn("[semos:emission] hub #{hub.id} : #{e.class} — #{e.message}")
      Result.one(:failed)
    end
  end
end
