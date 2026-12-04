import UIKit
import MapKit
import FirebaseAuth
import FirebaseFirestore
import CoreLocation

class CurrentLocationVC: UIViewController, UITableViewDelegate, UITableViewDataSource,
                         UISearchBarDelegate, MKLocalSearchCompleterDelegate {

    @IBOutlet weak var searchBar: UISearchBar!
    @IBOutlet weak var tableView: UITableView!
    @IBOutlet weak var errorMessage: UILabel!

    let db = Firestore.firestore()
    let completer = MKLocalSearchCompleter()
    var results = [MKLocalSearchCompletion]()
    let locationManager = CLLocationManager()

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.delegate = self
        tableView.dataSource = self
        searchBar.delegate = self
        completer.delegate = self
        completer.resultTypes = .address
        errorMessage.text = ""
        loadSavedLocation()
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

    // go back without saving changes
    @IBAction func cancelPressed(_ sender: Any) {
        dismiss(animated: true)
    }

    // save current location to firestore
    @IBAction func savePressed(_ sender: Any) {
        errorMessage.text = ""

        guard let location = searchBar.text,
              !location.trimmingCharacters(in: .whitespaces).isEmpty else {
            errorMessage.text = "Select a location first."
            searchBar.resignFirstResponder()
            return
        }
        
        guard let user = Auth.auth().currentUser else {
            errorMessage.text = "Error with saving new location!"
            searchBar.resignFirstResponder()
            return
        }
        
        db.collection("accounts").document(user.uid)
            .setData(["currentLocation": location], merge: true) { [weak self] error in
                guard let self = self else { return }
                if let error = error {
                    self.errorMessage.text = error.localizedDescription
                    self.searchBar.resignFirstResponder()
                } else {
                    self.dismiss(animated: true)
                }
            }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = completer.results.filter { result in
            !result.title.contains(where: { $0.isNumber })
        }
        tableView.reloadData()
    }
    
    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        print("Search error: \(error.localizedDescription)")
    }


    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return results.count + 1
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: "LocationCellIdentifier",
            for: indexPath
        )

        var content = cell.defaultContentConfiguration()
        if indexPath.row == 0 {
            content.text = "Use Current Location"
            content.secondaryText = "Use your current city and state"
            content.image = UIImage(systemName: "location.fill")
            content.imageProperties.tintColor = .systemBlue

        }
        else {
            content.text = results[indexPath.row - 1].title
            content.secondaryText = results[indexPath.row - 1].subtitle
        }

        cell.contentConfiguration = content

        return cell
    }
    
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        errorMessage.text = ""

        // if user presses current location, make sure they have permissions or display
        // an error message
        if indexPath.row == 0 {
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

            searchBar.text = location
            results = []
            tableView.reloadData()
            searchBar.resignFirstResponder()
            return
        }

        let completion = results[indexPath.row - 1]
        let request = MKLocalSearch.Request(completion: completion)

        MKLocalSearch(request: request).start { response, error in
            if let error = error {
                self.errorMessage.text = error.localizedDescription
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

            self.searchBar.text = location
            self.errorMessage.text = ""
            self.results = []
            self.tableView.reloadData()
            self.searchBar.resignFirstResponder()
        }
    }

    
    // load previously saved location when user opens the screen
    func loadSavedLocation() {
        guard let user = Auth.auth().currentUser else { return }

        db.collection("accounts").document(user.uid).getDocument { [weak self] document, error in
            guard let self = self else { return }

            if let error = error {
                print("Error retrieving location: \(error.localizedDescription)")
                return
            }

            guard let data = document?.data() else { return }

            if let location = data["currentLocation"] as? String {
                self.searchBar.text = location
            }
        }
    }
    
    // keyboard dismiss when tapping outside search bar
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        self.view.endEditing(true)
    }
}

