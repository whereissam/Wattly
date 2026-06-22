import AppIntents

enum WidgetMetric: String, AppEnum, CaseIterable, Sendable {
    case batteryLevel
    case batteryHealth
    case batteryTemperature
    case batteryCycles
    case timeRemaining
    case powerAdapter
    case powerConsumption
    case powerFlow
    case maximumCapacity
    case chargeStatus
    case lastCalibration
    case batterySpecs

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Battery Metric")

    static let caseDisplayRepresentations: [WidgetMetric: DisplayRepresentation] = [
        .batteryLevel: .init(title: "Battery Level", subtitle: "Current percentage and power source"),
        .batteryHealth: .init(title: "Battery Health", subtitle: "Health percentage with 30-day trend"),
        .batteryTemperature: .init(title: "Temperature", subtitle: "Current battery temperature"),
        .batteryCycles: .init(title: "Battery Cycles", subtitle: "Cycle count with 30-day trend"),
        .timeRemaining: .init(title: "Time Remaining", subtitle: "Time to full or empty"),
        .powerAdapter: .init(title: "Power Adapter", subtitle: "Adapter name, watts, voltage"),
        .powerConsumption: .init(title: "Power Consumption", subtitle: "System draw in watts"),
        .powerFlow: .init(title: "Power Flow", subtitle: "Energy flow diagram"),
        .maximumCapacity: .init(title: "Maximum Capacity", subtitle: "Battery capacity and wear"),
        .chargeStatus: .init(title: "Charge Status", subtitle: "Control state and indicators"),
        .lastCalibration: .init(title: "Last Calibration", subtitle: "Calibration date and warning"),
        .batterySpecs: .init(title: "Battery Specs", subtitle: "Model, chip, age"),
    ]
}
