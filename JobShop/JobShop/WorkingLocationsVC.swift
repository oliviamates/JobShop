import UIKit
import MapKit
import FirebaseAuth
import FirebaseFirestore
import CoreLocation

class WorkingLocationsVC: UIViewController, UITableViewDelegate, UITableViewDataSource,
                          UISearchBarDelegate, MKLocalSearchCompleterDelegate {

    @IBOutlet weak var searchBar: UISearchBar!
    @IBOutlet weak var tableView: UITableView!
    @IBOutlet weak var errorMessage: UILabel!
    
    let db = Firestore.firestore()
    let completer = MKLocalSearchCompleter()
    let locationManager = CLLocationManager()

    var results = [MKLocalSearchCompletion]()
    var savedLocations = [String]()
    var originalLocations = [String]()

    var isSearching: Bool {
        return !(searchBar.text ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        tableView.delegate = self
        tableView.dataSource = self
        searchBar.delegate = self
        completer.delegate = self
        completer.resultTypes = .address
        errorMessage.text = ""
        loadSavedLocations()
    }
    
    // save changes to firestore
    @IBAction func savePressed(_ sender: Any) {
        errorMessage.text = ""
        if let user = Auth.auth().currentUser {
            db.collection("accounts").document(user.uid)
                .setData(["workingLocations": savedLocations], merge: true) { err in
                    if let err = err {
                        self.errorMessage.text = "\(err.localizedDescription)"
                        self.searchBar.resignFirstResponder()
                    } else {
                        self.originalLocations = self.savedLocations
                        self.dismiss(animated: true)
                    }
                }
        } else {
            self.errorMessage.text = "Error saving working locations."
            self.searchBar.resignFirstResponder()
        }
    }
    
    // go back without saving changes
    @IBAction func cancelPressed(_ sender: Any) {
        savedLocations = originalLocations
        dismiss(animated: true)
    }
    
    // load previously saved working locations
    func loadSavedLocations() {
        if let user = Auth.auth().currentUser {
            db.collection("accounts").document(user.uid).getDocument { document, err in
                if let err = err {
                    self.errorMessage.text = "\(err.localizedDescription)"
                } else if let data = document?.data() {
                    self.savedLocations = data["workingLocations"] as? [String] ?? []
                    self.originalLocations = self.savedLocations
                } else {
                    self.savedLocations = []
                    self.originalLocations = []
                }
                self.tableView.reloadData()
            }
        }
    }

    // add a new working location
    func addLocation(_ name: String) {
        errorMessage.text = ""

        if savedLocations.contains(name) {
            return
        }

        savedLocations.append(name)
        tableView.reloadData()
    }

    // remove a working location
    func removeLocation(at index: Int) {
        errorMessage.text = ""
        savedLocations.remove(at: index)
        tableView.reloadData()
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        if searchText.isEmpty {
            results = []
            tableView.reloadData()
        } else {
            completer.queryFragment = searchText
        }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        // shows first 4 results so it doesn't take up too much space on the screen
        results = completer.results.filter { result in
            !result.title.contains(where: { $0.isNumber })
        }.prefix(4).map { $0 }

        tableView.reloadData()
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        print("Search error: \(error.localizedDescription)")
    }

    // two sections: saved locations and search results
    func numberOfSections(in tableView: UITableView) -> Int {
        return 2
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 {
            return isSearching ? results.count : 0
        }
        return savedLocations.count + 1
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 0 {
            return isSearching ? "Search results" : nil
        }
        return savedLocations.isEmpty ? "No working locations added yet" : "Your working locations"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {

        let cell = tableView.dequeueReusableCell(
            withIdentifier: "LocationCellIdentifier",
            for: indexPath
        )

        var content = cell.defaultContentConfiguration()

        if indexPath.section == 0 {
            // search suggestions with green plus icon
            content.text = results[indexPath.row].title
            content.secondaryText = results[indexPath.row].subtitle
            content.image = UIImage(systemName: "plus.circle")
            content.imageProperties.tintColor = UIColor(named: "DarkGreen")
        } else {
            // saved locations with red minus icon
            if indexPath.row == 0 {
                content.text = "Use Current Location"
                content.secondaryText = "Add your current city and state"
                content.image = UIImage(systemName: "location.fill")
                content.imageProperties.tintColor = .systemBlue
            } else {
                content.text = savedLocations[indexPath.row - 1]
                content.image = UIImage(systemName: "minus.circle")
                content.imageProperties.tintColor = .systemRed
            }
        }

        cell.contentConfiguration = content
        return cell
    }

    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        errorMessage.text = ""

        // tapping a saved location removes it
        if indexPath.section == 1 {
            if indexPath.row == 0 {
                // if the user pressed current location, make sure they have permission
                // or display an error message
                let status = locationManager.authorizationStatus

                switch status {
                case .notDetermined:
                    locationManager.requestWhenInUseAuthorization()
                    return

                case .denied, .restricted:
                    errorMessage.text = "Please enable location services for JobShop in Settings."
                    searchBar.resignFirstResponder()
                    return

                case .authorizedWhenInUse, .authorizedAlways:
                    break

                @unknown default:
                    errorMessage.text = "Unable to access your location. Please try again."
                    searchBar.resignFirstResponder()
                    return
                }

                let location = currCityAndState.trimmingCharacters(in: .whitespacesAndNewlines)

                guard !location.isEmpty else {
                    errorMessage.text = "Unable to retrieve your current location. Please try again."
                    (UIApplication.shared.delegate as? AppDelegate)?.checkLocationAuthorization()
                    searchBar.resignFirstResponder()
                    return
                }

                addLocation(location)
                return
            }

            removeLocation(at: indexPath.row - 1)
            return
        }

        // tapping a search result adds it
        let completion = results[indexPath.row]
        let request = MKLocalSearch.Request(completion: completion)

        MKLocalSearch(request: request).start { response, error in
            if let err = error {
                self.errorMessage.text = err.localizedDescription
                self.searchBar.resignFirstResponder()
                return
            }

            guard let placemark = response?.mapItems.first?.placemark else {
                self.errorMessage.text = "Unable to retrieve location."
                self.searchBar.resignFirstResponder()
                return
            }

            let city = placemark.locality ?? completion.title
            let state = placemark.administrativeArea ?? ""
            let location = state.isEmpty ? city : "\(city), \(state)"

            self.addLocation(location)
        }
    }
    
    // keyboard dismiss when tapping outside search bar
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        self.view.endEditing(true)
        searchBar.text = ""
        results = []
        completer.queryFragment = ""
        tableView.reloadData()
    }

}

