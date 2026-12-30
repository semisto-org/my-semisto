module Api
  module V1
    # v2 : l'onglet « Reporting » de l'Academy en React (`/app/academy/reporting/…`),
    # en lecture seule, dans le hub courant.
    #
    # La garde est celle des deux écrans v1 (`Academio::FinancesController` et
    # `Academio::ReportingController`, `InterfaceController` → grant `academio`) :
    # le scope `academio` d'`Api::V1::Academio::BaseController`, soit le jeton ∩ le
    # grant réel de la personne DANS ce hub, relu à chaque requête.
    #
    # Les chiffres sortent des services que lit la v1, jamais d'un second calcul :
    # `Academio::FinancialReport` (Finances) et `Academio::Remplissage` (Remplissage).
    class MyAcademyReportingController < Academio::BaseController
      # Finances (ex-« Argent ») : encaissé, attendu, en retard ; recettes, dépenses,
      # solde ; pot commun ; reste à encaisser ; bilans par type et par activité.
      # Même périmètre que la v1 : les activités academy du hub courant.
      def finances
        report = ::Academio::FinancialReport.new(Current.hub)
        render json: AcademyFinancesResource.new(report).serialize
      end

      # Remplissage : inscrits, places, présence, par type puis par date. Même
      # périmètre que la v1 : activités accessibles, actives, hors gabarits et démos.
      def remplissage
        remplissage = ::Academio::Remplissage.new(hub_academy_projects.hors_demo)
        render json: AcademyRemplissageResource.new(remplissage).serialize
      end

      # Canaux (2026-12-24) : comment les inscrit·es ont connu la formation. Les
      # sessions archivées comptent aussi : le récapitulatif ne perd pas son passé.
      def channels
        render json: AcademyReferralReportResource.new(::Academio::ReferralReport.new(channel_activities)).serialize
      end

      # The other half of the same screen: visitors and registrations by source,
      # read from Plausible. Apart, so that a slow Plausible never delays the answers.
      def traffic_sources
        render json: { academy_traffic_sources: ::Academio::TrafficSources.new(channel_activities).call }
      end

      private

      def channel_activities
        accessible_projects.where(status: %w[active archived], kind: "academy", is_template: false).hors_demo
      end
    end
  end
end
