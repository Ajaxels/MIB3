# Deep MIB - Network Panel

Configuration of workflows and network architectures for deep learning segmentation 
in Microscopy Image Browser.

---

## Overview

![Deep MIB Network panel](images/DeepLearningNetwork.png)

The **Network panel** in Deep MIB occupies the upper part of the interface and is used to select the workflow and convolutional network architecture for training deep learning models.

---

## Workflows

Start a new project by selecting a workflow:

- **2D Semantic**: clusters 2D image pixels of the same material together
- **2.5D Semantic**: uses 2D network architectures to process small subvolumes (3-9 stacks), segmenting only the central slice
- **3D Semantic**: clusters 3D image voxels of the same material together
- **2D Patch-wise**: predicts 2D images in blocks (patches), producing a downsampled image indicating object positions
- **2D Instance**: detects each object individually (each object gets a distinct label), using the SOLOv2 or StarDist network. See [2D Instance Segmentation](deepmib-instance.md)

---

## 2D Semantic workflow

???+ abstract "Application of DeepMIB for 2D semantic segmentation of mitochondria on TEM images"
    ![2D semantic segmentation example](images/DeepLearning_2D_semantic.jpg){.on-glb}

??? abstract "list of available network architectures for 2D semantic segmentation"
    The following architectures are available for 2D semantic segmentation:

    - **2D U-net**: a convolutional neural network developed for biomedical image segmentation at the University of Freiburg, Germany. it segments a 512x512 image in under a second on a modern GPU ([Wikipedia](https://en.wikipedia.org/wiki/U-Net)).  
      **References**:  
        - Ronneberger, O., et al. "U-Net: Convolutional Networks for Biomedical Image Segmentation." *MICCAI*, 2015 ([arXiv](https://arxiv.org/abs/1505.04597)).  
        - [MATLAB U-Net layers](https://se.mathworks.com/help/vision/ref/unetlayers.html).

    - **2D SegNet** *(MATLAB R2025b and older only)*: a convolutional network from the University of Cambridge, UK, designed for general image segmentation, less suited for microscopy data compared to U-net. MATLAB removed the function that builds it in R2026a, so the architecture is not offered there; projects that used it open with DeepLab v3+ instead and need retraining.  
      **References**:  
        - Badrinarayanan, V., et al. "SegNet: A Deep Convolutional Encoder-Decoder Architecture for Image Segmentation." *arXiv*, 2015 ([arXiv](https://arxiv.org/abs/1511.00561)).  
        - [MATLAB SegNet layers](https://se.mathworks.com/help/vision/ref/segnetlayers.html).

    - **2D DeepLabV3 (recommended)**: an efficient DeepLab v3+ network with selectable base networks (Resnet18, Resnet50, Xception, Inception-ResNet-v2), suitable for diverse segmentation tasks with grayscale or RGB inputs.  
        - **Resnet18**: 18-layer network, lightest option, quickest with low GPU needs, 224x224 input size, initialized with a pretrained EM/pathology template ([IEEE](https://ieeexplore.ieee.org/document/7780459)).  
        - **Resnet50**: 50-layer network, balanced performance, 224x224 input size, initialized with a pretrained EM/pathology template ([IEEE](https://ieeexplore.ieee.org/document/7780459)).  
        - **Xception** (*MATLAB version only*): 71-layer network, 299x299 input size ([arXiv](https://arxiv.org/abs/1610.02357)).  
        - **Inception-ResNet-v2** (*MATLAB version only*): 164-layer network, high GPU demands, 299x299 input size ([AAAI](https://dl.acm.org/doi/10.5555/3298023.3298188)).  

        **Encoder depth of DeepLab v3+** can be changed for Resnet18 and Resnet50:  

        - **4** (default): suits most datasets  
        - **3**: keeps more detail; try it when small objects are missed  
        - **5-7**: the network sees a larger area; try it when objects are large or can only be recognized 
        from their surroundings. Increase the input patch size as well: at least 128x128 pixels for the depth of 5, 256x256 for 6, and 512x512 for 7  

      **Reference**:  
        - Chen, L., et al. "Encoder-Decoder with Atrous Separable Convolution for Semantic Image Segmentation." *ECCV*, 2018 ([arXiv](https://arxiv.org/abs/1802.02611)).

---

## 2.5D Semantic workflow

???+ abstract "Architectures available in 2.5D workflows"
    <div class="h3-like">Depth to Color</div>
    Subslices are arranged as color channels for standard 2D architectures, 
    improving segmentation at a 1.4-1.6x slower training cost.  
    ![Depth to Color scheme](images/DeepLearningNetwork25Z2C.jpg){.on-glb}  
    Comparison of 2.5D vs. 2D results:  
    ![2.5D vs. 2D comparison](images/DeepLearning_25D_comparison.jpg){.on-glb}  
    Available architectures (see 2D semantic section for details):  
    - **Z2C + DLv3**: DeepLab v3 with Resnet18 or Resnet50 encoders  
    - **Z2C + U-net**: standard U-net as the template  
    - **Z2C + U-net + Encoder**: U-net with Resnet18 or Resnet50 encoders

???+ abstract "Notes on application of 2.5D workflows"

    Work with 2.5D workflows mirrors 2D workflows, with these differences:  
    - **Input images and labels**: use small substacks (3-9 sections), segmenting only the central slice, saved as separate files  
    - **Generation of patches for training**: auto-generate subvolumes via:  
      - *From models*:<br>
        `Ribbon → Model (or Masks) → Model (Mask) statistics → detect objects → right-click → Crop to a file`  
      - *From annotations*:<br>
        `Ribbon → Model → Annotations → right-click over selected annotations → Crop out patches around selected annotations`  
      See [:fontawesome-brands-youtube:{.red-color} Generation of patches for deep learning segmentation](https://youtu.be/QrKHgP76_R0?si=j_58ipCpp6Sn7r11)

---

## 3D Semantic workflow

The 3D Semantic workflow suits anisotropic or slightly anisotropic 3D datasets, leveraging multiple sections to train networks for enhanced 3D structure prediction.

???+ abstract "List of available network architectures for 3D semantic segmentation"
    - **3D U-net**: a U-net variant for volumetric image segmentation.  
      **References**:  
        - Cicek, Ö., et al. "3D U-Net: Learning Dense Volumetric Segmentation from Sparse Annotation." *MICCAI*, 2016 ([arXiv](https://arxiv.org/abs/1606.06650)).  
        - [MATLAB 3D U-Net layers](https://se.mathworks.com/help/vision/ref/unet3dlayers.html).  
    - **3D U-net anisotropic**: a hybrid of 2D and 3D U-nets, with 2D convolutions and max pooling at the top layer and 3D operations elsewhere, ideal for anisotropic voxels.

    ??? abstract "architecture of 3D U-net anisotropic"
        ![3D U-net anisotropic architecture](images/deeplearning_3d_Unet_Ani.png){.on-glb}

---

## 2D Patch-wise workflow

In the 2D Patch-wise workflow, training uses image patches representing specific classes. prediction processes images in blocks (with or without overlap), assigning each block a class. this is useful for quickly locating objects or targeting specific areas for semantic segmentation.

???+ abstract "Detection of nuclei using the 2D patch-wise workflow"
    Examples of patches for nuclei detection:  
    ![Nuclei patches](images/DeepLearning_2D_patchwise_patches2.png){.on-glb}  
    Prediction results:  
    - Green: predicted nuclei locations  
    - Red: predicted background  
    - Uncolored: skipped patches (dynamic masking)  
    ![Nuclei prediction](images/DeepLearningPredictDynMaskingResults.png){.on-glb}

??? abstract "Detection of spots using the 2D patch-wise workflow"
    Training patches for "spots" and "background":  
    ![Spots patches](images/DeepLearning_2D_patchwise_patches.png){.on-glb}  
    Synthetic spot detection example:  
    ![Spots prediction](images/DeepLearning_2D_patchwise.png){.on-glb}

??? abstract "List of available networks for the 2D patch-wise workflow"
    ???+ abstract "Comparison of different network architectures"
        Indicative speed comparison (credit: MathWorks Inc.):  
        ![Network speed comparison](https://se.mathworks.com/help/deeplearning/ug/pretrained_20b.png){.on-glb}

    <div class="h4-like">Resnet18</div>
    An 18-layer network, lightweight yet effective, with adjustable input size (default 224x224). in MATLAB MIB, it can use a pretrained ImageNet version ([ImageNet](http://www.image-net.org)).  
    **Reference**: 
        - He, K., et al. "Deep Residual Learning for Image Recognition." *IEEE CVPR*, 2016.

    <div class="h4-like">Resnet50</div>
    A 50-layer network, adjustable input size (default 224x224), pretrained on ImageNet in MATLAB MIB ([ImageNet](http://www.image-net.org)).  
    **References**:  
    - He, K., et al. "Deep Residual Learning for Image Recognition." *IEEE CVPR*, 2016.  
    - [Keras Resnet50](https://keras.io/api/applications/resnet/#resnet50-function).

    <div class="h4-like">Resnet101</div>
    A 101-layer network, adjustable input size (default 224x224), pretrained on ImageNet in MATLAB MIB ([ImageNet](http://www.image-net.org)).  
    **References**:  
    - He, K., et al. "Deep Residual Learning for Image Recognition." *IEEE CVPR*, 2016.  
    - [GitHub deep-residual-networks](https://github.com/KaimingHe/deep-residual-networks).

    <div class="h4-like">XCeption</div>
    A 71-layer network, computationally intensive, adjustable input size (default 299x299), pretrained on ImageNet in MATLAB MIB ([ImageNet](http://www.image-net.org)).  
    **Reference**:
         - Chollet, F. "Xception: Deep Learning with Depthwise Separable Convolutions." *arXiv*, 2017 ([arXiv](https://arxiv.org/abs/1610.02357)).

---

## 2D Instance workflow

Unlike the semantic workflows, which assign every pixel to a *class* (all objects of the same type share one label), the **2D Instance** workflow detects each object *individually* - every object receives its own distinct label, so touching or overlapping objects of the same type are separated.

???+ abstract "Application of DeepMIB for 2D instance segmentation"
    ![2D instance segmentation example](images/DeepLearning_2D_instance.png){.on-glb}

    Instance segmentation of mitochondria in zebrafish neuromast using SOLOv2 architecture.
 
    Sample was kindly provided by Aryan Kaveh and Elina Ikonen, University of Helsinki.

??? abstract "List of available network architectures for 2D instance segmentation"
    - **SOLOv2**: objects of any shape, such as cells with protrusions or organelles. Resnet18 or Resnet50 backbone; needs the *Computer Vision Toolbox Model for SOLO V2 Instance Segmentation* support package.  
      **References**:  
        - Wang, X., et al. "SOLOv2: Dynamic and Fast Instance Segmentation." *NeurIPS*, 2020 ([arXiv](https://arxiv.org/abs/2003.10152)).  
        - [MATLAB solov2](https://se.mathworks.com/help/vision/ref/solov2.html).

    - **StarDist**: round or oval objects, such as nuclei, round cells or vesicles, also when packed densely; a pretrained model for fluorescent nuclei can be [used without training](deepmib-instance.md#stardist-prediction-without-training) or fine-tuned.  
      **References**:  
        - Schmidt, U., et al. "Cell Detection with Star-Convex Polygons." *MICCAI*, 2018 ([arXiv](https://arxiv.org/abs/1806.03535)).  
        - Weigert, M., et al. "Star-convex Polyhedra for 3D Object Detection and Segmentation in Microscopy." *WACV*, 2020 ([arXiv](https://arxiv.org/abs/1908.03636)).

This workflow requires a preprocessing step that converts the ground-truth models into instance label files before training.

For full details on source data requirements, preprocessing, training and prediction, see [2D Instance Segmentation](deepmib-instance.md).

---

## Network filename

The <span class="widget widget-button">Network filename</span> button selects a file for saving or loading a network:

- In *Directories and Preprocessing* or *Train* tabs: defines the save file  
- In *Predict* tab: loads a pretrained network for prediction  

!!! info 
    
    The button is color-coded to match the active tab for ease of use.

!!! tip "DeepLab v3+ networks made with earlier versions of MIB"

    When such a network or its config file is opened, MIB offers to convert the network to the new format.
    The predictions stay the same, and the original file is kept with the `.old` extension.
    With **Keep the old format** the network can still be used for prediction and further training.

---

## GPU dropdown

The <span class="widget widget-dropdown">GPU</span> dropdown sets the execution environment:  
- **Name of a GPU**: lists available GPUs; select one for deep learning  
- **Multi-GPU**: uses multiple GPUs on one machine via a local parallel pool (shown if multiple GPUs are present)  
- **CPU only**: uses a single CPU  
- **Parallel** (under development): uses a local or remote parallel pool, prioritizing GPU workers if available  
Click the <span class="widget widget-button">?</span> button for GPU details.

??? abstract "GPU information dialog"
    ![GPU info dialog](images/DeepLearningNetwork_GPUinfo.png){.on-glb}

---

## Eye button

The <span class="widget widget-button">Eye</span> button loads and checks the network specified in *Network filename*, 
differing from the *Check network* button in the *Train* tab, which generates a network from parameters.

---

*Back to [MIB](../index.md) | [DeepMIB](index.md)*