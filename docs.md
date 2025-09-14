<!-- markdownlint-disable MD013 -->

# UV Time Travel Map API Documentation

## Overview

The UV API transforms 2D map coordinates based on real-world travel time, creating a "time-distorted" representation of space where distances are warped according to how long it takes to travel between locations. This creates a unique visualization where nearby places that take a long time to reach appear "pushed away" from a central reference point.

## API Endpoints

### Health Check

```txt
GET /health
```

**Response:**

```json
{
  "status": "ok"
}
```

### UV Coordinate Transformation

```txt
POST /uv
Content-Type: application/json
```

**Request Body:**

```json
{
  "centerX": -71.0929,
  "centerY": 42.357,
  "width": 0.01,
  "height": 0.01,
  "gridWidth": 100,
  "gridHeight": 100,
  "u": -71.093,
  "v": 42.358
}
```

**Response:**

```json
{
  "x": -71.09301,
  "y": 42.35801,
  "z": 8.33
}
```

## Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `centerX` | Double | Longitude of the viewbox center (reference point) |
| `centerY` | Double | Latitude of the viewbox center (reference point) |
| `width` | Double | Width of the viewbox in coordinate degrees |
| `height` | Double | Height of the viewbox in coordinate degrees |
| `gridWidth` | Integer | Grid resolution width (affects precision, not used in calculation) |
| `gridHeight` | Integer | Grid resolution height (affects precision, not used in calculation) |
| `u` | Double | Longitude of the coordinate to transform |
| `v` | Double | Latitude of the coordinate to transform |

## How It Works

1. **Time Travel Calculation**: Uses OSRM routing service to calculate actual travel time from the input coordinate `(u, v)` to the center `(centerX, centerY)`

1. **Vector Calculation**: Computes the geometric vector from center to the input point

1. **Time-Based Scaling**: Creates a scale factor from travel time:

   ```javascript
   scaleFactor = travelTimeSeconds / 3600.0  // Convert to hours
   ```

1. **Coordinate Transformation**:

   - Points stay on the line between center and original position
   - Distance from center is scaled proportionally to travel time
   - Z-coordinate represents "time difficulty" as elevation

1. **Output Coordinates**:

   ```javascript
   x = centerX + (u - centerX) * (1.0 + scaleFactor)
   y = centerY + (v - centerY) * (1.0 + scaleFactor)
   z = scaleFactor * 1000.0  // Time effect in meters
   ```

## Frontend Integration for Map Morphing

### UV Texture Mapping Approach

The API is designed to work with GPU-based vertex shaders for real-time map deformation:

#### 1. Grid-Based Sampling

```javascript
// Create a grid of UV coordinates covering your map viewport
const gridResolution = 50;
const bounds = {
  centerLon: -71.0929,
  centerLat: 42.357,
  width: 0.02,
  height: 0.02
};

// Generate grid points
const uvPoints = [];
for (let i = 0; i <= gridResolution; i++) {
  for (let j = 0; j <= gridResolution; j++) {
    const u = bounds.centerLon - bounds.width/2 + (bounds.width * i / gridResolution);
    const v = bounds.centerLat - bounds.height/2 + (bounds.height * j / gridResolution);
    uvPoints.push({u, v});
  }
}
```

#### 2. Batch Transform Coordinates

```javascript
// Transform all grid points through the API
const transformedGrid = await Promise.all(
  uvPoints.map(point =>
    fetch('/uv', {
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({
        centerX: bounds.centerLon,
        centerY: bounds.centerLat,
        width: bounds.width,
        height: bounds.height,
        gridWidth: gridResolution,
        gridHeight: gridResolution,
        u: point.u,
        v: point.v
      })
    }).then(r => r.json())
  )
);
```

#### 3. WebGL Vertex Shader Integration

```glsl
// Vertex shader for map morphing
attribute vec2 originalPos;
attribute vec3 transformedPos;
uniform mat4 projectionMatrix;
uniform mat4 viewMatrix;

void main() {
    // Use transformed coordinates for 3D positioning
    vec4 worldPos = vec4(transformedPos.x, transformedPos.y, transformedPos.z, 1.0);
    gl_Position = projectionMatrix * viewMatrix * worldPos;
}
```

#### 4. Texture Coordinate Mapping

```javascript
// Map original coordinates to transformed coordinates
const uvMapping = transformedGrid.map((transformed, index) => ({
  original: uvPoints[index],
  transformed: {
    x: transformed.x,
    y: transformed.y,
    z: transformed.z
  }
}));

// Use for texture coordinate interpolation in fragment shader
```

### React/Three.js Example

```javascript
import { useEffect, useState } from 'react';
import { Canvas, useFrame } from '@react-three/fiber';

function TimeDistortedMap({ bounds }) {
  const [vertices, setVertices] = useState([]);
  const [uvs, setUvs] = useState([]);

  useEffect(() => {
    async function generateMorphedGrid() {
      const grid = await generateUVGrid(bounds);
      const transformed = await transformGridPoints(grid);

      // Convert to Three.js geometry
      const vertices = transformed.flatMap(p => [p.x, p.y, p.z]);
      const uvs = transformed.flatMap((p, i) => [
        (i % gridResolution) / gridResolution,
        Math.floor(i / gridResolution) / gridResolution
      ]);

      setVertices(vertices);
      setUvs(uvs);
    }

    generateMorphedGrid();
  }, [bounds]);

  return (
    <Canvas>
      <mesh>
        <bufferGeometry>
          <bufferAttribute
            attachObject={['attributes', 'position']}
            array={new Float32Array(vertices)}
            itemSize={3}
            count={vertices.length / 3}
          />
          <bufferAttribute
            attachObject={['attributes', 'uv']}
            array={new Float32Array(uvs)}
            itemSize={2}
            count={uvs.length / 2}
          />
        </bufferGeometry>
        <meshBasicMaterial map={mapTexture} />
      </mesh>
    </Canvas>
  );
}
```

## Use Cases

### 1. **Transit-Time Maps**

Visualize how public transit affects perceived distances in a city.

### 2. **Traffic Visualization**

Show how traffic congestion warps the spatial relationship between locations.

### 3. **Accessibility Mapping**

Demonstrate how travel accessibility changes the "shape" of a neighborhood.

### 4. **Urban Planning**

Analyze how transportation infrastructure affects spatial relationships.

## Performance Considerations

- **Caching**: Cache transformed coordinates as travel times don't change frequently
- **Grid Resolution**: Balance detail vs. API call volume (50x50 grid = 2,500 requests)
- **Batch Processing**: Process grid transformations in parallel
- **Update Frequency**: Travel times are relatively stable, update periodically not real-time

## Error Handling

The API handles various edge cases:

- **NaN Coordinates**: Returns safe defaults (0,0,0)
- **Invalid Routing**: Returns 0 travel time for unreachable locations
- **Network Errors**: Standard HTTP error codes

## Mathematical Foundation

The transformation preserves the **directional relationship** between points and the center while scaling **distance based on temporal accessibility**:

```txt
Given: Center C(cx, cy), Point P(u, v)
Vector: V = P - C = (u - cx, v - cy)
Travel Time: T = routing_time(P, C)
Scale: S = T / 3600  // hours
Result: R = C + V * (1 + S) + (0, 0, S * 1000)
```

This creates a **time-space manifold** where Euclidean geometry is warped by transportation infrastructure.
