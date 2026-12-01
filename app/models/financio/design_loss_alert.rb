# 2026-10-24 (Michael) — UN PROJET DE DESIGN EN COURS QUI GLISSE VERS UNE PERTE.
#
# Même règle que le bénéfice net des projets terminés (#1654) : ce qui rentre
# moins les dépenses ventilées, sans déduire le temps. Pour un projet en cours,
# ce qui rentre est l'OFFRE acceptée (`AcceptedBudget`) : on la compare aux
# dépenses déjà ventilées (freelances, plants…).
#
#   • « À surveiller » dès que les dépenses atteignent 80 % de l'offre ;
#   • « En perte » quand elles la dépassent.
#
# Sans montant d'offre, on ne juge rien : ce n'est pas un projet sain, c'est un
# projet qu'on ne sait pas lire.
#
# Le badge se calcule à l'affichage. Le PING, lui, part une fois par seuil
# franchi vers le haut (`projects.design_loss_alert_level` retient le dernier),
# chaque matin (`DesignLossAlertJob`) : Nova écrit aux membres directs du projet
# et aux personnes qui ont la lentille Finances du hub. Si le projet repasse sous
# un seuil (offre revue, dépense déventilée), l'alerte se réarme.
module Financio
  class DesignLossAlert
    WATCH_RATIO = 0.8
    RANKS = { nil => 0, "watch" => 1, "loss" => 2 }.freeze

    Status = Struct.new(:level, :quote_cents, :expenses_cents, keyword_init: true) do
      def percent = (expenses_cents * 100.0 / quote_cents).round
      def watch? = level == "watch"
      def loss? = level == "loss"
    end

    def self.level(quote_cents, expenses_cents)
      return nil unless quote_cents.to_i.positive?
      ratio = expenses_cents.to_f / quote_cents
      return "loss" if ratio > 1
      "watch" if ratio >= WATCH_RATIO
    end

    def self.in_progress?(project)
      project.kind == "design" && project.status == "active" && !project.is_template &&
        project.design_outcome.blank? && !project.design_completed?
    end

    # nil quand il n'y a rien à signaler (ou rien à juger).
    def self.status(project, quote_cents:, expenses_cents:)
      return nil unless in_progress?(project)
      level = level(quote_cents, expenses_cents)
      level && Status.new(level: level, quote_cents: quote_cents, expenses_cents: expenses_cents)
    end

    def self.in_progress_projects(hub)
      hub.projects.where(kind: "design", status: "active", is_template: false, design_outcome: [ nil, "" ])
         .where("projects.design_phase IS DISTINCT FROM 'completed'")
    end

    def self.run!
      Hub.find_each { check_hub!(_1) }
    end

    def self.check_hub!(hub)
      projects = in_progress_projects(hub).to_a
      return if projects.empty?

      ids = projects.map(&:id)
      quotes = AcceptedBudget.for_projects(ids).transform_values(&:cents)
      expenses = ExpenseAllocation.joins(:expense).where(expenses: { hub_id: hub.id }, project_id: ids)
                                  .group(:project_id).sum(:amount_cents)
      projects.each do |project|
        level = level(quotes[project.id], expenses[project.id].to_i)
        stored = project.design_loss_alert_level.presence
        next if level == stored

        if RANKS[level] > RANKS[stored]
          ping!(project, Status.new(level: level, quote_cents: quotes[project.id], expenses_cents: expenses[project.id].to_i))
        end
        project.update_column(:design_loss_alert_level, level)
      end
    end

    def self.recipients(project)
      hub = project.hub
      members = User.where(id: project.project_memberships.where(direct: true).select(:user_id))
      finances = User.where(id: InterfaceGrant.where(hub_id: hub.id, interface: "financio").select(:user_id))
      members.or(finances).where(id: hub.memberships.select(:user_id)).reject(&:ai?)
    end

    def self.ping!(project, status)
      nova = User.nova
      path = Rails.application.routes.url_helpers.project_reporting_path(project)
      text = I18n.t("financio.design_loss_alert.ping.#{status.level}",
                    project: project.name, percent: status.percent,
                    expenses: money(status.expenses_cents), quote: money(status.quote_cents))
      html = "<div>#{ERB::Util.html_escape(text)} " \
             "<a href=\"#{ERB::Util.html_escape(path)}\">#{ERB::Util.html_escape(I18n.t("financio.design_loss_alert.ping.link"))}</a></div>"
      recipients(project).each do |user|
        conversation = PingConversation.one_on_one(hub: project.hub, users: [ nova, user ])
        conversation.ping_messages.create!(creator: nova, rich_body: html)
      end
    end

    def self.money(cents)
      ActiveSupport::NumberHelper.number_to_delimited((cents / 100.0).round, delimiter: " ") + " €"
    end
  end
end
