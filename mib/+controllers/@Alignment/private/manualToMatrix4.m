function matrix4 = manualToMatrix4(matrix3)
% MANUALTOMATRIX4 - 3x3 2-D affine (column convention) to the 4x4 ``Matrix`` of an ``hgtransform``.
%
% Syntax:
%   .. code-block:: matlab
%
%      matrix4 = manualToMatrix4(matrix3)
%
% Private helper of the Manual mode (:meth:`manualRender`, :meth:`manualButtonDown`).
% ``matrix3`` maps ``[x; y; 1]``; the z row and column stay identity.

% Updates
%

matrix4 = eye(4);
matrix4(1:2, 1:2) = matrix3(1:2, 1:2);
matrix4(1:2, 4) = matrix3(1:2, 3);
end
