{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Constants
import Geometry
import Grid

import Control.Monad.IO.Class (liftIO)
import Data.Aeson
import GHC.Generics
import Web.Scotty qualified as S

-- Request data structure
data UVRequest = UVRequest
  { centerX :: Double
  , centerY :: Double
  , width :: Double
  , height :: Double
  , gridWidth :: Int
  , gridHeight :: Int
  , u :: Double
  , v :: Double
  }
  deriving (Generic, Show)

-- Response data structure
data UVResponse = UVResponse
  { x :: Double
  , y :: Double
  , z :: Double
  }
  deriving (Generic, Show)

instance FromJSON UVRequest
instance ToJSON UVResponse

-- Convert UVRequest to GridSchema and Coordinate
requestToParams :: UVRequest -> (GridSchema, Coordinate)
requestToParams req =
  let schema = ((centerX req, centerY req), width req, height req, gridWidth req, gridHeight req)
      coords = (u req, v req)
   in (schema, coords)

-- Convert Point to UVResponse
pointToResponse :: Point -> UVResponse
pointToResponse (px, py, pz) = UVResponse px py pz

-- Main UV endpoint
uvEndpoint :: S.ActionM ()
uvEndpoint = do
  req <- S.jsonData :: S.ActionM UVRequest
  let (schema, coords) = requestToParams req
  result <- liftIO $ getUV schema coords
  let response = pointToResponse result
  S.json response

main :: IO ()
main = do
  putStrLn "UV API server starting on port 3000..."
  S.scotty 3000 $ do
    -- Health check endpoint
    S.get "/health" $ do
      S.json $ object ["status" .= ("ok" :: String)]

    -- Main UV endpoint
    S.post "/uv" uvEndpoint

    -- Handle preflight OPTIONS requests
    S.options "/uv" $ do
      pass
