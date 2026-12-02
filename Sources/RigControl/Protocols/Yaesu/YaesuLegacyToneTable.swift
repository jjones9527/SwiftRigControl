// Manufacturer tone tables: FT-100 Operating Manual pp.51/99 and
// FT-847 Operating Manual p.93. Both have 39 tones; 206.5 Hz is absent.
// Hamlib 49d0aeb's FT-100 table repeats two entries, and its FT-847
// table inserts 206.5 Hz into a 39-code map. Do not inherit those defects.
enum YaesuLegacyToneTable {
    static let ctcss = [670,693,719,744,770,797,825,854,885,915,948,974,1000,1035,
        1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,
        1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503]
}
