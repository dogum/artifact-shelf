/// Orbits a point inside the tank.
#[derive(Clone, Copy, Debug)]
pub struct Camera {
    pub target: [f32; 3],
    /// Radians around the vertical axis.
    pub yaw: f32,
    /// Radians above the horizon.
    pub pitch: f32,
    pub distance: f32,
    /// Vertical field of view, radians.
    pub fov: f32,
    /// Slides the picture up the screen, as a share of half its height, to
    /// leave room for controls underneath.
    pub lift: f32,
}

pub type V3 = [f32; 3];

impl Camera {
    /// Where it is, and which way is right, up and ahead.
    pub fn axes(&self) -> (V3, V3, V3, V3) {
        let (sy, cy) = self.yaw.sin_cos();
        let (sp, cp) = self.pitch.sin_cos();
        let back = [sy * cp, sp, cy * cp];
        let eye = std::array::from_fn(|k| self.target[k] + back[k] * self.distance);
        let ahead = back.map(|x| -x);
        let right = [cy, 0.0, -sy];
        let up = [-sy * sp, cp, -cy * sp];
        (eye, right, up, ahead)
    }

    /// World-space ray through a point on screen, each axis from -1 to 1
    /// with y up.
    pub fn ray(&self, x: f32, y: f32, aspect: f32) -> (V3, V3) {
        let (eye, r, u, a) = self.axes();
        let z = (self.fov * 0.5).tan();
        let d: V3 =
            std::array::from_fn(|k| a[k] + r[k] * x * aspect * z + u[k] * (y - self.lift) * z);
        let l = d.iter().map(|x| x * x).sum::<f32>().sqrt();
        (eye, d.map(|x| x / l))
    }

    /// The other way round from `ray`: where a point is in the window, and how
    /// far ahead.
    pub fn project(&self, p: [f32; 3], aspect: f32) -> [f32; 3] {
        let (pos, right, up, ahead) = self.axes();
        let r: [f32; 3] = std::array::from_fn(|k| p[k] - pos[k]);
        let dot = |a: [f32; 3]| a[0] * r[0] + a[1] * r[1] + a[2] * r[2];
        let zoom = (self.fov * 0.5).tan();
        let z = dot(ahead);
        [dot(right) / z / (zoom * aspect), dot(up) / z / zoom + self.lift, z]
    }
}
