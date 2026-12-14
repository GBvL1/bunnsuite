import Foundation
import BunnSDK

/// Cities that get a themed skyline. A place picks the nearest one within 40 km, else the generic bunny town.
/// Not every city on earth: the biggest of most European and American countries plus the major Asian and
/// South American ones. Add a line to add a city.
struct City {
    var name: String, lat: Double, lon: Double, style: Style, sig: Landmark?

    private static func c(_ n: String, _ lat: Double, _ lon: Double, _ s: Style, _ sig: Landmark? = nil) -> City {
        City(name: n, lat: lat, lon: lon, style: s, sig: sig)
    }

    static let all: [City] = europe + americas + asia + oceania

    static let europe: [City] = [
        c("London", 51.507, -0.128, .oldTown, .london), c("Birmingham", 52.486, -1.890, .oldTown), c("Manchester", 53.481, -2.243, .oldTown),
        c("Glasgow", 55.864, -4.252, .oldTown), c("Liverpool", 53.408, -2.992, .harbour), c("Edinburgh", 55.953, -3.188, .oldTown),
        c("Dublin", 53.350, -6.260, .oldTown), c("Cork", 51.898, -8.470, .harbour),
        c("Paris", 48.857, 2.352, .oldTown, .paris), c("Marseille", 43.296, 5.370, .harbour), c("Lyon", 45.764, 4.836, .oldTown),
        c("Toulouse", 43.604, 1.444, .oldTown), c("Nice", 43.710, 7.262, .harbour),
        c("Madrid", 40.417, -3.704, .oldTown), c("Barcelona", 41.385, 2.173, .oldTown, .barcelona), c("Valencia", 39.470, -0.376, .harbour),
        c("Seville", 37.389, -5.984, .colonial), c("Zaragoza", 41.649, -0.888, .oldTown),
        c("Lisbon", 38.722, -9.139, .harbour), c("Porto", 41.158, -8.629, .harbour),
        c("Rome", 41.903, 12.496, .classical, .rome), c("Milan", 45.464, 9.190, .modern), c("Naples", 40.852, 14.268, .harbour),
        c("Turin", 45.070, 7.687, .oldTown), c("Florence", 43.770, 11.256, .oldTown),
        c("Berlin", 52.520, 13.405, .oldTown, .berlin), c("Hamburg", 53.551, 9.994, .harbour), c("Munich", 48.137, 11.575, .oldTown),
        c("Cologne", 50.938, 6.960, .oldTown), c("Frankfurt", 50.110, 8.682, .modern),
        c("Amsterdam", 52.368, 4.904, .oldTown, .amsterdam), c("Rotterdam", 51.924, 4.478, .modern), c("The Hague", 52.078, 4.300, .oldTown), c("Utrecht", 52.091, 5.122, .oldTown),
        c("Brussels", 50.850, 4.352, .oldTown), c("Antwerp", 51.220, 4.400, .harbour), c("Ghent", 51.054, 3.725, .oldTown),
        c("Zurich", 47.377, 8.541, .mountain), c("Geneva", 46.204, 6.143, .mountain), c("Basel", 47.559, 7.588, .oldTown), c("Bern", 46.948, 7.447, .mountain),
        c("Vienna", 48.208, 16.374, .oldTown), c("Graz", 47.071, 15.439, .oldTown), c("Salzburg", 47.809, 13.055, .mountain), c("Innsbruck", 47.269, 11.404, .mountain),
        c("Prague", 50.076, 14.438, .oldTown), c("Brno", 49.195, 16.608, .oldTown),
        c("Warsaw", 52.230, 21.012, .modern), c("Krakow", 50.065, 19.945, .oldTown), c("Wroclaw", 51.108, 17.039, .oldTown), c("Gdansk", 54.352, 18.646, .harbour), c("Poznan", 52.409, 16.931, .oldTown),
        c("Budapest", 47.498, 19.040, .oldTown), c("Debrecen", 47.531, 21.627, .oldTown),
        c("Bucharest", 44.427, 26.103, .oldTown), c("Cluj", 46.770, 23.590, .oldTown),
        c("Sofia", 42.698, 23.322, .domes), c("Plovdiv", 42.150, 24.750, .domes),
        c("Athens", 37.984, 23.728, .classical, .athens), c("Thessaloniki", 40.640, 22.944, .harbour),
        c("Belgrade", 44.787, 20.457, .oldTown), c("Zagreb", 45.815, 15.982, .oldTown), c("Split", 43.508, 16.440, .harbour), c("Ljubljana", 46.056, 14.506, .oldTown),
        c("Bratislava", 48.149, 17.107, .oldTown), c("Sarajevo", 43.856, 18.413, .mosque), c("Tirana", 41.328, 19.819, .modern),
        c("Stockholm", 59.329, 18.069, .oldTown, .stockholm), c("Gothenburg", 57.709, 11.975, .harbour), c("Malmo", 55.605, 13.004, .harbour),
        c("Oslo", 59.914, 10.752, .harbour, .oslo), c("Bergen", 60.391, 5.322, .harbour),
        c("Copenhagen", 55.676, 12.568, .oldTown, .copenhagen), c("Aarhus", 56.163, 10.204, .harbour),
        c("Helsinki", 60.170, 24.938, .domes), c("Reykjavik", 64.147, -21.942, .mountain),
        c("Tallinn", 59.437, 24.754, .oldTown), c("Riga", 56.950, 24.105, .oldTown), c("Vilnius", 54.687, 25.280, .oldTown),
        c("Moscow", 55.756, 37.617, .domes, .moscow), c("Saint Petersburg", 59.931, 30.361, .domes), c("Novosibirsk", 55.030, 82.920, .modern),
        c("Kyiv", 50.450, 30.523, .domes), c("Kharkiv", 49.994, 36.231, .domes), c("Odesa", 46.483, 30.723, .harbour),
        c("Minsk", 53.900, 27.567, .modern), c("Chisinau", 47.010, 28.864, .oldTown),
        c("Istanbul", 41.008, 28.978, .mosque, .istanbul), c("Ankara", 39.933, 32.860, .mosque), c("Izmir", 38.423, 27.143, .harbour),
        c("Valletta", 35.899, 14.514, .harbour), c("Luxembourg", 49.611, 6.132, .oldTown),
    ]

    static let americas: [City] = [
        c("New York", 40.713, -74.006, .modern, .newYork), c("Los Angeles", 34.052, -118.244, .modern), c("Chicago", 41.878, -87.630, .modern),
        c("Houston", 29.760, -95.370, .modern), c("Phoenix", 33.448, -112.074, .modern), c("Philadelphia", 39.953, -75.165, .oldTown),
        c("San Antonio", 29.424, -98.494, .colonial), c("San Diego", 32.716, -117.161, .harbour), c("Dallas", 32.777, -96.797, .modern),
        c("San Jose", 37.339, -121.894, .modern), c("Austin", 30.267, -97.743, .modern), c("Seattle", 47.606, -122.332, .modern, .seattle),
        c("San Francisco", 37.775, -122.419, .modern, .sanFrancisco), c("Boston", 42.360, -71.059, .oldTown), c("Washington", 38.907, -77.037, .classical),
        c("Miami", 25.762, -80.192, .harbour), c("Denver", 39.739, -104.990, .mountain), c("Atlanta", 33.749, -84.388, .modern),
        c("Las Vegas", 36.170, -115.140, .modern), c("New Orleans", 29.951, -90.072, .colonial), c("Honolulu", 21.307, -157.858, .harbour),
        c("Toronto", 43.653, -79.383, .modern, .toronto), c("Montreal", 45.502, -73.567, .oldTown), c("Vancouver", 49.283, -123.121, .mountain),
        c("Calgary", 51.045, -114.057, .mountain), c("Ottawa", 45.421, -75.697, .oldTown), c("Edmonton", 53.546, -113.491, .modern), c("Quebec City", 46.813, -71.208, .oldTown),
        c("Mexico City", 19.433, -99.133, .colonial), c("Guadalajara", 20.659, -103.349, .colonial), c("Monterrey", 25.687, -100.316, .mountain),
        c("Puebla", 19.042, -98.206, .colonial), c("Tijuana", 32.515, -117.038, .modern), c("Cancun", 21.161, -86.851, .harbour),
        c("Havana", 23.113, -82.366, .colonial), c("Santo Domingo", 18.486, -69.931, .colonial), c("San Juan", 18.466, -66.106, .harbour),
        c("Panama City", 8.983, -79.517, .modern), c("Guatemala City", 14.634, -90.507, .colonial), c("San Jose CR", 9.929, -84.091, .colonial),
        c("Kingston", 17.997, -76.793, .harbour),
        c("Rio de Janeiro", -22.907, -43.173, .harbour, .rio), c("Sao Paulo", -23.551, -46.633, .modern), c("Brasilia", -15.794, -47.882, .modern),
        c("Salvador", -12.971, -38.501, .colonial), c("Fortaleza", -3.732, -38.527, .harbour), c("Belo Horizonte", -19.917, -43.934, .mountain),
        c("Recife", -8.048, -34.877, .harbour), c("Porto Alegre", -30.035, -51.218, .harbour), c("Curitiba", -25.430, -49.272, .modern), c("Manaus", -3.119, -60.022, .harbour),
        c("Buenos Aires", -34.604, -58.382, .colonial), c("Cordoba AR", -31.420, -64.188, .colonial), c("Rosario", -32.947, -60.640, .harbour),
        c("Santiago", -33.449, -70.669, .mountain), c("Valparaiso", -33.047, -71.613, .harbour),
        c("Lima", -12.046, -77.043, .colonial), c("Cusco", -13.532, -71.967, .mountain),
        c("Bogota", 4.711, -74.072, .mountain), c("Medellin", 6.244, -75.581, .mountain), c("Cali", 3.452, -76.532, .modern), c("Cartagena", 10.391, -75.479, .colonial),
        c("Caracas", 10.481, -66.904, .mountain), c("Quito", -0.181, -78.468, .mountain), c("Guayaquil", -2.171, -79.922, .harbour),
        c("La Paz", -16.490, -68.119, .mountain), c("Santa Cruz", -17.784, -63.182, .modern), c("Montevideo", -34.901, -56.164, .harbour), c("Asuncion", -25.264, -57.576, .colonial),
    ]

    static let asia: [City] = [
        c("Tokyo", 35.682, 139.759, .modern, .tokyo), c("Osaka", 34.694, 135.502, .pagoda), c("Kyoto", 35.012, 135.768, .pagoda),
        c("Yokohama", 35.444, 139.638, .harbour), c("Nagoya", 35.181, 136.906, .pagoda), c("Sapporo", 43.062, 141.354, .modern), c("Fukuoka", 33.590, 130.402, .modern),
        c("Shanghai", 31.230, 121.474, .modern, .shanghai), c("Beijing", 39.904, 116.407, .pagoda), c("Guangzhou", 23.129, 113.264, .modern),
        c("Shenzhen", 22.543, 114.058, .modern), c("Chengdu", 30.573, 104.066, .pagoda), c("Chongqing", 29.563, 106.552, .modern),
        c("Wuhan", 30.593, 114.305, .pagoda), c("Hong Kong", 22.320, 114.169, .modern), c("Xi'an", 34.342, 108.940, .pagoda),
        c("Hangzhou", 30.274, 120.155, .pagoda), c("Nanjing", 32.060, 118.797, .pagoda), c("Tianjin", 39.343, 117.361, .modern),
        c("Seoul", 37.567, 126.978, .modern), c("Busan", 35.180, 129.076, .harbour), c("Taipei", 25.033, 121.565, .modern),
        c("Singapore", 1.352, 103.820, .modern, .singapore), c("Bangkok", 13.756, 100.502, .pagoda), c("Hanoi", 21.028, 105.854, .pagoda),
        c("Ho Chi Minh City", 10.823, 106.630, .modern), c("Kuala Lumpur", 3.139, 101.687, .modern), c("Jakarta", -6.209, 106.846, .modern),
        c("Manila", 14.600, 120.984, .modern), c("Phnom Penh", 11.556, 104.928, .pagoda), c("Yangon", 16.841, 96.173, .pagoda),
        c("Mumbai", 19.076, 72.878, .harbour), c("Delhi", 28.614, 77.209, .mosque), c("Bangalore", 12.972, 77.594, .modern),
        c("Kolkata", 22.573, 88.364, .colonial), c("Chennai", 13.083, 80.270, .harbour), c("Hyderabad", 17.385, 78.487, .mosque),
        c("Karachi", 24.861, 67.010, .mosque), c("Lahore", 31.520, 74.359, .mosque), c("Dhaka", 23.811, 90.413, .mosque),
        c("Kathmandu", 27.717, 85.324, .pagoda), c("Colombo", 6.927, 79.861, .harbour),
        c("Dubai", 25.205, 55.271, .modern, .dubai), c("Abu Dhabi", 24.454, 54.377, .mosque), c("Riyadh", 24.714, 46.675, .modern),
        c("Jeddah", 21.543, 39.173, .mosque), c("Mecca", 21.389, 39.858, .mosque), c("Tehran", 35.689, 51.389, .mosque), c("Baghdad", 33.315, 44.366, .mosque),
        c("Tel Aviv", 32.085, 34.782, .modern), c("Jerusalem", 31.768, 35.214, .mosque), c("Doha", 25.285, 51.531, .modern), c("Kuwait City", 29.376, 47.977, .modern),
        c("Baku", 40.409, 49.867, .modern), c("Tbilisi", 41.715, 44.827, .oldTown), c("Yerevan", 40.181, 44.514, .oldTown), c("Amman", 31.954, 35.911, .mosque), c("Beirut", 33.894, 35.502, .harbour),
        c("Tashkent", 41.299, 69.240, .mosque), c("Almaty", 43.238, 76.945, .mountain), c("Astana", 51.169, 71.449, .modern), c("Ulaanbaatar", 47.886, 106.906, .modern),
    ]

    static let oceania: [City] = [
        c("Sydney", -33.869, 151.209, .harbour, .sydney), c("Melbourne", -37.814, 144.963, .modern), c("Brisbane", -27.470, 153.026, .harbour),
        c("Perth", -31.951, 115.861, .modern), c("Auckland", -36.849, 174.763, .harbour), c("Wellington", -41.287, 174.776, .harbour),
    ]
}
