// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

public struct MapSizeEstimate: Sendable {
    public let likely: Int
    public let lower: Int
    public let upper: Int
    public let usesNearbyMap: Bool
}

/// A pre-download planning heuristic, not a capacity guarantee. Measured
/// baselines and comparable local builds estimate density; regions vary widely.
public enum MapSizer {
    private static let overhead=4096.0
    private static let calibrationArea=12.084146490947115
    private static func score(_ recipe: MapRecipe) -> Double {
        let weights: [String:Double] = ["roads":5,"paths":1,"buildings":30,"landuse":1,
            "water":1,"places":0.2,"food":0.5,"shops":0.5,"transport":0.4,
            "marinas":0.2,"mooring":0.2,"bridges":0.5,"seamarks":0.2]
        return Set(recipe.categories).sorted().reduce(0) { result,key in
            result + (key == "buildings" && recipe.detail != "full" ? 0 : weights[key,default:0])
        }
    }
    public static func estimate(_ recipe: MapRecipe, areaKm2: Double, history: [HistoryItem]=[]) -> MapSizeEstimate? {
        guard areaKm2.isFinite,areaKm2>0,!recipe.categories.isEmpty,let first=recipe.geometry.first,first.count==2 else{return nil}
        let currentScore=score(recipe)
        guard currentScore>0 else{return nil}
        let land=["overview":51200.0,"balanced":72704.0,"full":455680.0]
        let water=["overview":35328.0,"balanced":41984.0,"full":69632.0]
        var standard=recipe
        // Select the measured reference from content, never a hidden legacy preset.
        let hasLandDetail = !Set(recipe.categories).isDisjoint(with:["paths","landuse","buildings","food","shops","transport"])
        let calibrationProfile=hasLandDetail ? "land" : "water"
        standard.categories=InfoCategory.defaults(for:calibrationProfile).sorted()
        // Calibration land builds included buildings, even though new maps default to off.
        if calibrationProfile == "land" {standard.categories.append("buildings")}
        let baseline=(calibrationProfile == "water" ? water : land)[recipe.detail,default:60416]
        var density=(baseline-overhead)/calibrationArea/max(0.1,score(standard))
        var nearby=false
        let origin=GeoPoint(first[0],first[1])
        // Styles 2...6 changed label assignment, not the underlying geometry
        // encoding. Actual comparable builds stayed close in size. Older builds
        // remain estimates only: MapRecipe.hasSameContents still rejects them
        // for exact-size reuse, preview selection and sending.
        func comparableStyle(_ version:Int)->Bool {
            version==recipe.styleVersion || ((2...6).contains(version) && (2...6).contains(recipe.styleVersion))
        }
        let currentCategories=Set(recipe.categories)
        var best:(cost:Double,created:String,density:Double)?
        for item in history {
            guard item.complete,item.origin=="local_build",let old=item.config,
                  comparableStyle(old.styleVersion),old.detail==recipe.detail,
                  let area=item.areaKm2,area.isFinite,area>0,let point=old.geometry.first,point.count==2,
                  score(old)>0,Double(item.size)>overhead else{continue}
            let distance=origin.distance(to:GeoPoint(point[0],point[1]))
            let ratio=areaKm2/area
            guard distance<30_000,ratio>0.1,ratio<10 else{continue}
            let oldCategories=Set(old.categories)
            let union=Double(currentCategories.union(oldCategories).count)
            let difference=1-Double(currentCategories.intersection(oldCategories).count)/max(1,union)
            let sameGeometry=old.geometry==recipe.geometry
            // Match content and footprint before recency. A recent small urban
            // sample with buildings is a poor reference for a large mixed area.
            let versionPenalty=old.styleVersion==recipe.styleVersion ? 0.0 : 0.25
            let footprintBonus=sameGeometry ? 2.0 : 0.0
            let contentPenalty=4*difference+abs(log(score(old)/currentScore))
            let cost=contentPenalty+abs(log(ratio))+distance/30_000+versionPenalty-footprintBonus
            if best == nil || cost<best!.cost || (cost==best!.cost && item.created>best!.created) {
                best=(cost,item.created,(Double(item.size)-overhead)/area/score(old))
            }
        }
        if let best {density=best.density;nearby=true}
        let net=areaKm2*currentScore*density
        // Wider range without a comparable local map. This interval is an
        // indication, not a statistical confidence interval or hard bound.
        let low=overhead+net*(nearby ? 0.55 : 0.2)
        let high=overhead+net*(nearby ? 1.9 : 6)
        return MapSizeEstimate(likely:Int(overhead+net),lower:Int(low),upper:Int(high),usesNearbyMap:nearby)
    }
}
