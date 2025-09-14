module Grid where

type Intersection = (Int, Int)
type GridEntry a = (Intersection, [a])
type Grid a = [GridEntry a]
type Coordinate = (Double, Double)
type GridSchema = (Coordinate, Double, Double, Int, Int)
type Point = (Double, Double, Double)

sample :: GridSchema -> Intersection -> Coordinate
sample ((cx, cy), w, h, nw, nh) (x, y) =
  ( cx + w * fromIntegral x / fromIntegral nw
  , cy + h * fromIntegral y / fromIntegral nh
  )

plot :: GridSchema -> Coordinate -> Intersection
plot ((cx, cy), w, h, nw, nh) (x, y) =
  ( round (fromIntegral nw / w * (x - cx))
  , round (fromIntegral nh / h * (y - cy))
  )

initialize :: Grid Point
initialize = [((0, 0), [origin])]
 where
  origin :: Point
  origin = (0, 0, 0)

initializeIO :: Grid (IO Point)
initializeIO = [((0, 0), [origin])]
 where
  origin :: IO Point
  origin = pure (0, 0, 0)

gridConcat :: Grid a -> [a]
gridConcat = concatMap snd

splice :: Grid a -> (Int, Int) -> a -> Grid a
splice grid (x, y) value =
  map
    (\((i, j), xs) -> if (i, j) == (x, y) then ((i, j), value : xs) else ((i, j), xs))
    grid

inject :: Grid a -> (Int, Int) -> [a] -> Grid a
inject grid (x, y) (v : vs) = foldr (\v acc -> splice acc (x, y) v) grid vs

fetch :: Grid a -> (Int, Int) -> [a]
fetch grid (x, y) = gridConcat $ filter (\((i, j), _) -> (i, j) == (x, y)) grid

visited :: (Eq a) => Grid a -> GridSchema -> Coordinate -> Bool
visited grid schema (x, y) = fetch grid (plot schema (x, y)) /= []

adjacent ::
  (Eq a) => Grid a -> GridSchema -> Double -> Double -> Coordinate -> [(Coordinate, [a])]
adjacent grid schema@((cx, cy), w, h, nw, nh) boxw boxh (x, y) =
  let
    neighbors = [(x - boxw / 2, y), (x + boxw / 2, y), (x, y - boxh / 2), (x, y + boxh / 2)]
   in
    map
      (\(x, y) -> ((x, y), fetch grid (plot schema (x, y))))
      (filter (visited grid schema) neighbors)
