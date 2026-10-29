# Platzhalter für PB-801. Gibt eine Liste von Warntexten zurück, leer = keine Warnung.
# PB-801 sollte hier später eine Stapelvariante ergänzen, damit nicht pro Karte abgefragt wird.
class PiBoardPlanCheck
  def self.warnings_for(_issue)
    []
  end
end